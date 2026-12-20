import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:azin_forex/core/network/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Sent = ({String path, String? auth, String contentType, String body});

/// Records each request, body included, and answers with what [answer] says.
class RecordingAdapter implements HttpClientAdapter {
  RecordingAdapter(this.answer);
  final FutureOr<(int, Object)> Function(Sent request) answer;
  final sent = <Sent>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final bytes = <int>[if (body != null) await for (final part in body) ...part];
    final request = (
      path: o.path,
      auth: o.headers['Authorization'] as String?,
      contentType: '${o.headers[Headers.contentTypeHeader]}',
      body: utf8.decode(bytes, allowMalformed: true),
    );
    sent.add(request);
    final (status, data) = await answer(request);
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecordingAdapter api;
  late RecordingAdapter refresh;
  late ApiClient client;

  /// The API takes only the new token, and answers it with [afterRefresh].
  void setUpClient((int, Object) afterRefresh, {int refreshStatus = 200}) {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'old', 'refresh_token': 'r1'});
    api = RecordingAdapter((r) => r.auth == 'Bearer new' ? afterRefresh : (401, {'message': 'Unauthorized'}));
    refresh = RecordingAdapter((_) => (refreshStatus, {'accessToken': 'new', 'refreshToken': 'r2'}));
    client = ApiClient(refreshDio: Dio()..httpClientAdapter = refresh)..dio.httpClientAdapter = api;
  }

  const soon = Timeout(Duration(seconds: 10));

  test('an upload is sent again whole after the login was renewed', () async {
    setUpClient((201, {'id': 'd1'}));
    final res = await client.dio.post(
      '/wallet/deposits',
      data: FormData.fromMap({
        'amount': '25.00',
        'receipt': MultipartFile.fromBytes(utf8.encode('PICTURE'), filename: 'r.jpg'),
      }),
      options: Options(contentType: 'multipart/form-data'),
    );
    expect(res.data, {'id': 'd1'});
    expect(api.sent, hasLength(2));
    final again = api.sent.last;
    expect(again.auth, 'Bearer new');
    expect(again.body, allOf(contains('25.00'), contains('PICTURE'), contains('filename="r.jpg"')));
    // The header must name the boundary the new body really uses.
    final boundary = RegExp('boundary=(.+)').firstMatch(again.contentType)!.group(1)!;
    expect(again.body, startsWith('--$boundary'));
  }, timeout: soon);

  test('an error on the second try reaches the caller', () async {
    setUpClient((409, {'code': 'too_many_pending'}));
    await expectLater(
      client.dio.get('/wallet'),
      throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'status', 409)),
    );
  }, timeout: soon);

  test('a request refused with the new token too is not repeated for ever', () async {
    setUpClient((401, {'message': 'Unauthorized'}));
    await expectLater(client.dio.get('/wallet'), throwsA(isA<DioException>()));
    expect(api.sent, hasLength(2));
    expect(refresh.sent, hasLength(1));
  }, timeout: soon);

  test('requests that fail together renew the login once', () async {
    setUpClient((200, {'ok': true}));
    final all = await Future.wait([for (var i = 0; i < 3; i++) client.dio.get('/a$i')]);
    expect(all.map((r) => r.statusCode), everyElement(200));
    expect(refresh.sent, hasLength(1));
  }, timeout: soon);
}
