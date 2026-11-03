/// AI 多模态（识图）请求形态守卫 —— 2026-11-03「上传材料 → AI 自动识图」。
///
/// 守的是**线上协议**：带图消息的 `content` 必须是 `[{type:text},{type:image_url}]`
/// 数组；不带图仍是字符串（旧行为不变）；图片不落盘；识图模型名可覆盖主模型。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/ai/data/ai_stream.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';

void main() {
  AiConfig cfg({String model = 'deepseek-chat', String vision = ''}) => AiConfig(
    id: 't',
    name: 't',
    presetId: 'custom',
    baseUrl: 'https://api.deepseek.com/v1',
    model: model,
    visionModel: vision,
    apiKey: 'sk-test',
  );

  AiChatMessage msg({
    String content = 'hi',
    List<String> images = const [],
  }) => AiChatMessage(
    id: 'm',
    role: AiRole.user,
    content: content,
    images: images,
    createdAt: DateTime(2026, 11, 3),
  );

  group('多模态消息', () {
    test('带图片 → content 是 text + image_url 数组', () {
      final wire = msg(images: ['data:image/jpeg;base64,AAA']).toWire();
      expect(wire['role'], 'user');
      final content = wire['content'] as List;
      expect(content, hasLength(2));
      expect(content.first, {'type': 'text', 'text': 'hi'});
      expect(content.last, {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,AAA'},
      });
    });

    test('多张图 + 空正文：只有 image_url 段（不发空 text 段）', () {
      final content =
          msg(content: '', images: ['data:image/png;base64,A', 'data:image/png;base64,B'])
              .toWire()['content'] as List;
      expect(content, hasLength(2));
      expect(content.every((p) => (p as Map)['type'] == 'image_url'), isTrue);
    });

    test('不带图片 → content 仍是字符串（旧行为不变）', () {
      expect(msg().toWire()['content'], 'hi');
    });

    test('图片不落盘：历史 JSON 往返后 images 为空、正文还在', () {
      final back = AiChatMessage.fromJson(
        msg(images: ['data:image/png;base64,BBB']).toJson(),
      );
      expect(back.images, isEmpty);
      expect(back.content, 'hi');
    });

    test('copyWith 保留 images（否则组装请求时图片会被悄悄丢）', () {
      final withImage = msg(images: ['data:image/png;base64,C']);
      expect(withImage.copyWith(content: 'x').images, isNotEmpty);
    });
  });

  group('请求体', () {
    test('modelOverride 换掉主模型（识图模型）', () {
      final body = buildAiRequestBody(
        config: cfg(vision: 'gpt-4o'),
        messages: [msg()],
        modelOverride: 'gpt-4o',
      );
      expect(body['model'], 'gpt-4o');
    });

    test('不传 modelOverride → 用主模型', () {
      expect(
        buildAiRequestBody(config: cfg(), messages: [msg()])['model'],
        'deepseek-chat',
      );
    });

    test('本地报错消息不进 messages（沿用旧口径）', () {
      final err = AiChatMessage(
        id: 'e',
        role: AiRole.user,
        content: 'x',
        isError: true,
        createdAt: DateTime(2026, 11, 3),
      );
      final body = buildAiRequestBody(config: cfg(), messages: [msg(), err]);
      expect(body['messages'] as List, hasLength(1));
    });

    test('识图请求走非流式（stream=false 且不带 stream_options）', () {
      final body = buildAiRequestBody(
        config: cfg(),
        messages: [msg(images: ['data:image/png;base64,D'])],
        streamOverride: false,
      );
      expect(body['stream'], isFalse);
      expect(body.containsKey('stream_options'), isFalse);
      final content = (body['messages'] as List).single['content'] as List;
      expect(content.last['type'], 'image_url');
    });
  });
}
