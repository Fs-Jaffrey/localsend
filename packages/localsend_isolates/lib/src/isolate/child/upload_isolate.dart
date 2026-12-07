import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/rust/api/cancel.dart';
import 'package:localsend_isolates/rust/api/http.dart';
import 'package:localsend_isolates/src/isolate/child/http_provider.dart';
import 'package:localsend_isolates/src/isolate/child/main.dart';
import 'package:localsend_isolates/src/isolate/dto/send_to_isolate_data.dart';
import 'package:localsend_isolates/src/task/upload/http_upload.dart';
import 'package:localsend_isolates/util/android_channel.dart';
import 'package:localsend_isolates/util/rust.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:typed_isolates/typed_isolates.dart';

/// How many files of a [HttpUploadFilesTask] are uploaded in parallel.
/// Remaining files are downgraded to serial once the live upload speed stays
/// below [_weakSpeedThreshold] so a weak Wi-Fi link does not get drowned by
/// competing concurrent streams.
const _concurrency = 2;

/// Average upload speed below this threshold (MB/s) means "weak link, stop
/// parallelism". Uses the recent [_speedSampleWindow] samples to decide.
const _weakSpeedThreshold = 1.0;

/// Number of recent speed samples averaged together before deciding whether
/// to degrade. Three resumable chunks (≈1.5 MiB) smooth out an ACK round-trip
/// without masking a sustained weak link.
const _speedSampleWindow = 3;

/// How often a single file is uploaded at most when the receiver keeps
/// rejecting it with a checksum mismatch (HTTP 422).
/// Must not exceed MAX_UPLOAD_ATTEMPTS of the Rust server which stops
/// accepting retries at some point.
const _maxUploadAttempts = 3;

/// Size of one resumable chunk. A failed chunk is retried from its beginning,
/// so a weak Wi-Fi connection only loses at most this much progress.
const _resumeChunkSize = 512 * 1024;

/// How often one chunk is retried before reporting failure. A failure of the
/// first chunk falls back to a full upload for receivers without resume support.
const _maxChunkAttempts = 8;

/// Weak Wi-Fi needs time to recover; immediate retries mostly repeat the same failure.
const _initialChunkRetryDelay = Duration(milliseconds: 500);
const _maxChunkRetryDelay = Duration(seconds: 5);

/// Rolling speed tracker shared by every file of one task. Each successful
/// chunk upload (or full file) contributes one MB/s sample; the moving average
/// decides whether to stop spawning new parallel uploads.
class _SpeedTracker {
  final List<double> _samples = [];

  void record(int bytes, Duration elapsed) {
    if (bytes <= 0 || elapsed.inMicroseconds <= 0) return;
    final mbPerSec = bytes / (1024 * 1024) / elapsed.inMicroseconds * 1e6;
    _samples.add(mbPerSec);
    if (_samples.length > _speedSampleWindow) {
      _samples.removeRange(0, _samples.length - _speedSampleWindow);
    }
  }

  bool get isWeak {
    if (_samples.length < _speedSampleWindow) return false;
    final avg = _samples.reduce((a, b) => a + b) / _samples.length;
    return avg < _weakSpeedThreshold;
  }
}

sealed class BaseHttpUploadTask {}

class HttpUploadFile {
  final String remoteFileToken;
  final String fileId;
  final String? filePath;
  final List<int>? fileBytes;
  final int fileSize;

  HttpUploadFile({
    required this.remoteFileToken,
    required this.fileId,
    required this.filePath,
    required this.fileBytes,
    required this.fileSize,
  });
}

/// Uploads a list of files as one isolate task.
///
/// This task is intended to replace the file scheduling loop in the parent
/// isolate. Up to [_concurrency] files are uploaded in parallel and progress
/// is reported across the complete list.
class HttpUploadFilesTask implements BaseHttpUploadTask {
  final String? remoteSessionId;
  final List<HttpUploadFile> files;
  final Device device;

  HttpUploadFilesTask({
    required this.remoteSessionId,
    required this.files,
    required this.device,
  });
}

class HttpUploadCancelTask implements BaseHttpUploadTask {
  final int taskId;

  HttpUploadCancelTask({required this.taskId});
}

/// A message sent from the upload isolate to the main isolate
/// reporting the state of a single file of a [HttpUploadFilesTask].
sealed class HttpUploadEvent {
  final String fileId;

  HttpUploadEvent({required this.fileId});
}

/// The upload of the file has started.
class HttpUploadFileStartedEvent extends HttpUploadEvent {
  HttpUploadFileStartedEvent({required super.fileId});
}

/// The upload progress of the file in the range [0, 1].
class HttpUploadFileProgressEvent extends HttpUploadEvent {
  final double progress;

  HttpUploadFileProgressEvent({
    required super.fileId,
    required this.progress,
  });
}

/// The file has been uploaded successfully.
class HttpUploadFileFinishedEvent extends HttpUploadEvent {
  HttpUploadFileFinishedEvent({required super.fileId});
}

/// The upload of the file has failed. The next file is still uploaded.
class HttpUploadFileFailedEvent extends HttpUploadEvent {
  final String error;

  HttpUploadFileFailedEvent({
    required super.fileId,
    required this.error,
  });
}

/// Map of cancel tokens for each task.
/// Task ID -> CancelToken
final _cancelTokenProvider = Provider((ref) => <int, RsCancellationToken>{});

/// Performs one HTTP upload request.
///
/// [requestFileId] may carry a resumable `@<offset>@<length>` suffix; the
/// application-level [HttpUploadFile.fileId] stays unchanged for progress
/// events and for the UI.
Future<void> _uploadSingle({
  required Ref ref,
  required RsHttpClient client,
  required HttpUploadFilesTask uploadTask,
  required HttpUploadFile file,
  required String requestFileId,
  required Stream<List<int>>? stream,
  required String? path,
  required int? fileDescriptor,
  required int contentLength,
  required void Function(double progress) onSendProgress,
  required RsCancellationToken cancelToken,
}) {
  return ref.read(httpUploadProvider).upload(
        client: client,
        stream: stream,
        path: path,
        fileDescriptor: fileDescriptor,
        contentLength: contentLength,
        target: uploadTask.device,
        remoteSessionId: uploadTask.remoteSessionId,
        fileId: requestFileId,
        token: file.remoteFileToken,
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
}

/// Uploads [file] in fixed-size chunks so an interrupted request only loses
/// the current chunk. Each chunk is acknowledged with HTTP 200 before the
/// next one starts, which is what makes the resume point reliable.
Future<void> _uploadInChunks({
  required Ref ref,
  required int taskId,
  required RsHttpClient client,
  required HttpUploadFilesTask uploadTask,
  required HttpUploadFile file,
  required String? filePath,
  required RsCancellationToken cancelToken,
  required void Function(double progress) onSendProgress,
  _SpeedTracker? speedTracker,
}) async {
  final fileSize = file.fileSize;
  var offset = 0;
  while (offset < fileSize) {
    if (!ref.read(_cancelTokenProvider).containsKey(taskId)) {
      return;
    }
    final length = _resumeChunkSize < fileSize - offset ? _resumeChunkSize : fileSize - offset;
    final end = offset + length;
    Object? lastError;
    var retryDelay = _initialChunkRetryDelay;

    for (var attempt = 1; attempt <= _maxChunkAttempts; attempt++) {
      if (!ref.read(_cancelTokenProvider).containsKey(taskId)) {
        return;
      }
      final chunkStream = file.fileBytes != null
          ? Stream<List<int>>.value(file.fileBytes!.sublist(offset, end))
          : File(filePath!).openRead(offset, end);
      final chunkStart = DateTime.now();
      try {
        await _uploadSingle(
          ref: ref,
          client: client,
          uploadTask: uploadTask,
          file: file,
          requestFileId: '${file.fileId}@$offset@$length',
          stream: chunkStream,
          path: null,
          fileDescriptor: null,
          contentLength: length,
          onSendProgress: (progress) {
            final overall = (offset + progress * length) / fileSize;
            onSendProgress(overall.clamp(0.0, 1.0).toDouble());
          },
          cancelToken: cancelToken,
        );
        speedTracker?.record(length, DateTime.now().difference(chunkStart));
        lastError = null;
        break;
      } catch (e) {
        lastError = e;
        if (attempt < _maxChunkAttempts) {
          await Future<void>.delayed(retryDelay);
          final nextRetryDelay = retryDelay * 2;
          retryDelay = nextRetryDelay > _maxChunkRetryDelay ? _maxChunkRetryDelay : nextRetryDelay;
        }
      }
    }

    if (lastError != null) {
      if (offset > 0) {
        // Chunks before this offset were acknowledged. Do not throw that
        // progress away by restarting the whole file after a network outage.
        throw lastError;
      }

      // The receiver may not support seeking (e.g. an Android SAF document).
      // Fall back to one ordinary full upload from byte 0 on the same session.
      final fullStart = DateTime.now();
      await _uploadSingle(
        ref: ref,
        client: client,
        uploadTask: uploadTask,
        file: file,
        requestFileId: file.fileId,
        stream: file.fileBytes != null ? Stream<List<int>>.value(file.fileBytes!) : null,
        path: filePath,
        fileDescriptor: null,
        contentLength: fileSize,
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
      speedTracker?.record(fileSize, DateTime.now().difference(fullStart));
      return;
    }

    offset = end;
    onSendProgress(offset / fileSize);
  }
}

Future<void> setupHttpUploadIsolate(
  Stream<SendToIsolateData<IsolateTask<BaseHttpUploadTask>>> receiveFromMain,
  void Function(IsolateTaskStreamResult<HttpUploadEvent>) sendToMain,
  InitialData initialData,
) async {
  await setupChildIsolateHelper(
    debugLabel: 'HttpUploadIsolate',
    receiveFromMain: receiveFromMain,
    sendToMain: sendToMain,
    initialData: initialData,
    init: (ref) async {
      // Initialize the platform method channel so getFileDescriptorAndroid
      // (used to resolve "content://" files) works inside this isolate.
      BackgroundIsolateBinaryMessenger.ensureInitialized(
        ref.read(syncProvider).rootIsolateToken as RootIsolateToken,
      );
    },
    handler: (ref, task) async {
      final HttpUploadFilesTask uploadTask;
      switch (task.data) {
        case HttpUploadFilesTask task:
          uploadTask = task;
          break;
        case HttpUploadCancelTask task:
          final cancelToken = ref.read(_cancelTokenProvider)[task.taskId];
          cancelToken?.cancel();
          ref.read(_cancelTokenProvider).remove(task.taskId);
          return;
      }

      // One client for the whole task: pinned to the receiver, so no file
      // content can be streamed to a different peer, and shared by all files
      // of the task so the connection is reused.
      final client = ref.read(httpProvider).pinnedTo(uploadTask.device.fingerprint);

      final cancelToken = createCancellationToken();
      ref.read(_cancelTokenProvider).putIfAbsent(task.id, () => cancelToken);
      try {
        // One speed tracker for the whole task: every concurrent file adds its
        // MB/s samples so the link pressure from parallel uploads is visible
        // in the average. Once we see a sustained weak link, files that haven't
        // started yet are queued one at a time — we do not interrupt a file
        // already in flight because its progress would be lost.
        final speedTracker = _SpeedTracker();

        Future<void> uploadOne(HttpUploadFile file) async {
          if (!ref.read(_cancelTokenProvider).containsKey(task.id)) {
            return;
          }

          sendToMain(
            IsolateTaskStreamResult.event(
              id: task.id,
              data: HttpUploadFileStartedEvent(fileId: file.fileId),
            ),
          );

          void reportProgress(double progress) {
            sendToMain(
              IsolateTaskStreamResult.event(
                id: task.id,
                data: HttpUploadFileProgressEvent(
                  fileId: file.fileId,
                  progress: progress,
                ),
              ),
            );
          }

          try {
            final filePath = file.filePath;
            final isContentUri = filePath?.startsWith('content://') ?? false;
            final canResume = file.fileBytes != null || (filePath != null && !isContentUri);

            if (canResume) {
              await _uploadInChunks(
                ref: ref,
                taskId: task.id,
                client: client,
                uploadTask: uploadTask,
                file: file,
                filePath: filePath,
                cancelToken: cancelToken,
                onSendProgress: reportProgress,
                speedTracker: speedTracker,
              );
            } else {
              // A content URI can only be read as a whole, so keep the
              // original full-file upload for that case.
              for (var attempt = 1; ; attempt++) {
                final fileDescriptor = await getFileDescriptorAndroid(uri: filePath!);
                final fullStart = DateTime.now();
                try {
                  await _uploadSingle(
                    ref: ref,
                    client: client,
                    uploadTask: uploadTask,
                    file: file,
                    requestFileId: file.fileId,
                    stream: null,
                    path: null,
                    fileDescriptor: fileDescriptor,
                    contentLength: file.fileSize,
                    onSendProgress: reportProgress,
                    cancelToken: cancelToken,
                  );
                  speedTracker.record(file.fileSize, DateTime.now().difference(fullStart));
                  break;
                } on RsHttpClientError_StatusCode catch (e) {
                  if (e.status != 422 || attempt >= _maxUploadAttempts) {
                    rethrow;
                  }
                  // The receiver discarded the file because its checksum did
                  // not match (e.g. the file changed while being read).
                }
              }
            }

            sendToMain(
              IsolateTaskStreamResult.event(
                id: task.id,
                data: HttpUploadFileFinishedEvent(fileId: file.fileId),
              ),
            );
          } catch (e) {
            sendToMain(
              IsolateTaskStreamResult.event(
                id: task.id,
                data: HttpUploadFileFailedEvent(
                  fileId: file.fileId,
                  error: e.humanErrorMessage,
                ),
              ),
            );
          }
        }

        // A simple semaphore that starts with [_concurrency] permits and hands
        // them out as slots open. When the speed tracker reports a weak link,
        // new permits are held back so the queue drains one file at a time.
        final permitController = StreamController<void>(broadcast: true);
        var permits = _concurrency;
        void releasePermit() {
          if (speedTracker.isWeak) {
            // One permit at a time on a weak link.
            permits = 1;
          } else if (permits < _concurrency) {
            permits++;
          }
          permitController.add(null);
        }

        Future<void> waitForPermit() async {
          // First few chunks always run parallel — no speed data yet.
          if (permits > 0) {
            permits--;
            return;
          }
          await for (final _ in permitController.stream) {
            if (permits > 0) {
              permits--;
              return;
            }
          }
        }

        final futures = <Future<void>>[];
        for (final file in uploadTask.files) {
          await waitForPermit();
          futures.add(uploadOne(file).whenComplete(releasePermit));
        }
        await Future.wait(futures);
        await permitController.close();

        sendToMain(
          IsolateTaskStreamResult.done(
            id: task.id,
          ),
        );
      } finally {
        ref.read(_cancelTokenProvider).remove(task.id);
      }
    },
  );
}
