#!/usr/bin/env python3
"""在固定 audio_service 副本中接入 Android 媒体通知折叠卡。"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
from urllib.parse import urljoin, urlparse
from urllib.request import url2pathname


VERSION = '0.18.18'
PACKAGE_SHA256 = 'cb122c7c2639d2a992421ef96b67948ad88c5221da3365ccef1031393a76e044'
JAVA_SHA256 = '538dc027311ea070eea883f6dbf6b0e339c6c609cf6b395d018e359caea36938'
JAVA_PATH = 'android/src/main/java/com/ryanheise/audioservice/AudioService.java'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package-cache', type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    lock = (root / 'pubspec.lock').read_text(encoding='utf-8')
    block = re.search(r'^  audio_service:\n(?:(?!^  [A-Za-z0-9_]+:).|\n)*', lock, re.M)
    if block is None or f'version: "{VERSION}"' not in block.group():
        raise SystemExit('audio_service 固定版本不匹配')
    if PACKAGE_SHA256 not in block.group():
        raise SystemExit('audio_service 固定包摘要不匹配')
    source = args.package_cache
    if source is None:
        config = root / '.dart_tool/package_config.json'
        packages = json.loads(config.read_text(encoding='utf-8'))['packages']
        package = next(item for item in packages if item['name'] == 'audio_service')
        uri = urlparse(urljoin(config.as_uri(), package['rootUri']))
        if uri.scheme != 'file':
            raise SystemExit('audio_service 必须来自已核验的本地依赖缓存')
        source = Path(url2pathname(uri.path))
    source = source.resolve()
    if source.name != f'audio_service-{VERSION}':
        raise SystemExit('audio_service 缓存版本不匹配')
    package_hash = source.parent.parent.parent / 'hosted-hashes' / source.parent.name / f'audio_service-{VERSION}.sha256'
    if package_hash.read_text(encoding='utf-8').strip() != PACKAGE_SHA256:
        raise SystemExit('audio_service 缓存包摘要不匹配')
    original = (source / JAVA_PATH).read_bytes()
    if hashlib.sha256(original).hexdigest() != JAVA_SHA256:
        raise SystemExit('audio_service 原始通知实现摘要不匹配')
    target = root / '.ik-packages/audio_service'
    if target.exists():
        raise SystemExit('audio_service 隔离副本已存在，请核对本次构建目录')
    override = root / 'pubspec_overrides.yaml'
    expected = 'dependency_overrides:\n'
    if override.exists():
        expected += '  just_audio:\n    path: .ik-packages/just_audio\n'
        if override.read_text(encoding='utf-8') != expected:
            raise SystemExit('现有依赖覆盖配置不匹配')
    before = b'        // TODO: Look at setColorized\n'
    metadata = (b'        if (mediaMetadata != null) {\n'
                b'            MediaDescriptionCompat description = mediaMetadata.getDescription();\n')
    style = b'        final MediaStyle style = new MediaStyle()\n'
    if any(original.count(line) != 1 for line in (before, metadata, style)):
        raise SystemExit('通知补丁未命中唯一位置')
    patched = original.replace(before, b'        builder.setColorized(false);\n')
    patched = patched.replace(metadata,
        b'        MediaDescriptionCompat description = mediaMetadata == null ? null : mediaMetadata.getDescription();\n'
        b'        if (description != null) {\n')
    patched = patched.replace(style,
        b'        final MediaStyle style = LukMediaCard.style(this, builder, description)\n')
    view = root / 'scripts/notification-view'
    shutil.copytree(source, target, ignore=shutil.ignore_patterns('.git', '.dart_tool', '.gradle', 'build'))
    shutil.copytree(view / 'res', target / 'android/src/main/res', dirs_exist_ok=True)
    shutil.copyfile(view / 'LukMediaCard.java', (target / JAVA_PATH).with_name('LukMediaCard.java'))
    (target / JAVA_PATH).write_bytes(patched)
    override.write_text(expected + '  audio_service:\n    path: .ik-packages/audio_service\n', encoding='utf-8')
    print('audio_service 0.18.18 隔离通知补丁通过，元数据、装饰媒体卡与模板着色各命中 1 处')


if __name__ == '__main__':
    main()
