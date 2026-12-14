"""校验 iPhone 应用身份并生成供个人签名工具使用的 IPA。"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--profile', choices=['full', 'product-only', 'product-offline'], default='full')
parser.add_argument('--effects-dir', type=Path, help='本次离线产品作业已经核实的音效证据目录')
parser.add_argument('--verify-extensions', action='store_true', help='核对本次发布所需的歌词、桌面组件和分享扩展')
args = parser.parse_args()
profile = args.profile
product_only = profile in ('product-only', 'product-offline')
offline_sources = profile == 'product-offline'
if bool(args.effects_dir) != bool(os.environ.get('IOS_PRODUCT_EFFECTS_RUN')) or (args.effects_dir and not offline_sources):
    raise SystemExit('产品音效须同时提供本次运行号、证据目录和离线打包模式。')
if os.environ.get('IOS_ACCEPTANCE_PROFILE', 'full') != profile:
    raise SystemExit('打包 profile 必须与本次工作流显式选择的验收模式一致。')
native_gate = 'IOS_SANDBOX_GATE_PASSED' if product_only else 'IOS_NATIVE_GATE_PASSED'
required_gates = [native_gate, 'IOS_RUNTIME_GATE_PASSED']
if not offline_sources:
    required_gates.append('IOS_APP_GATE_PASSED')
if any(os.environ.get(key) != '1' for key in required_gates):
    if offline_sources:
        raise SystemExit('先通过本次原生沙箱与完整运行时门，再生成离线基包。')
    raise SystemExit('先通过本次原生沙箱、完整运行时和正式入口启动门，再生成交付包。')
if product_only:
    sandbox_report = os.environ.get('IOS_SANDBOX_REPORT')
    if not sandbox_report:
        raise SystemExit('缺少本次产品沙箱九项完整报告，停止打包。')
    sandbox = json.loads(Path(sandbox_report).read_text(encoding='utf-8'))
    expected = {'totalTestCount': 9, 'passedTests': 9, 'failedTests': 0, 'skippedTests': 0, 'expectedFailures': 0}
    if any(sandbox.get(key) != value for key, value in expected.items()):
        raise SystemExit('本次产品沙箱没有实际通过完整九项，停止打包。')
version = json.loads((root / 'lukmusic-version.json').read_text(encoding='utf-8'))
if offline_sources:
    network = {'complete': False, 'outcome': 'not_run', 'summary': None}
else:
    report_path = os.environ.get('IOS_NETWORK_REPORT')
    if not report_path:
        raise SystemExit('缺少本次完整音源联网报告，停止打包。')
    network = json.loads(Path(report_path).read_text(encoding='utf-8'))
    if network.get('complete') is not True or network.get('outcome') not in ('passed', 'degraded'):
        raise SystemExit('本次音源联网报告不完整，停止打包。')
app = root / 'build/ios/iphoneos/Runner.app'
effects_evidence = None
defines = json.loads((root / 'ios/lukmusic-defines.json').read_text(encoding='utf-8'))
if args.effects_dir:
    from ios_product_effects import release_record
    defines, effects_evidence = release_record(root, app, args.effects_dir)
if offline_sources:
    assets = app / 'Frameworks/App.framework/flutter_assets/assets'
    sources = assets / 'bundled-sources'
    manifest = sources / 'manifest.json'
    empty_manifest = {'schemaVersion': 1, 'productVersion': version['version'], 'productBuild': version['build'], 'sources': []}
    if json.loads(manifest.read_text(encoding='utf-8')) != empty_manifest:
        raise SystemExit('离线基包必须包含当前产品版本的空音源清单。')
    extra_sources = any(path.is_file() and path != manifest for path in sources.rglob('*'))
    samples = any(path.is_file() for path in (assets / 'source-acceptance').rglob('*'))
    if extra_sources or samples:
        raise SystemExit('离线基包不得包含额外音源文件或验收样本。')
    if args.effects_dir and (assets / 'audio-effects/android-presets/probe-48000.mp3').exists():
        raise SystemExit('音效产品基包包含独立 MP3 验收素材。')
info = plistlib.loads((app / 'Info.plist').read_bytes())
expected = {
    'CFBundleDisplayName': 'LukMusic',
    'CFBundleIdentifier': 'app.videomusic.player',
    'CFBundleShortVersionString': version['version'],
    'CFBundleVersion': str(version['build']),
}
for key, value in expected.items():
    if info.get(key) != value:
        raise SystemExit(f'iOS 应用身份或版本不一致：{key}')
extensions = {}
if args.verify_extensions:
    expected_extensions = {
        'app.videomusic.player.widgets': 'com.apple.widgetkit-extension',
        'app.videomusic.player.share': 'com.apple.share-services',
    }
    for extension in (app / 'PlugIns').glob('*.appex'):
        ext = plistlib.loads((extension / 'Info.plist').read_bytes())
        identifier = ext['CFBundleIdentifier']
        point = ext['NSExtension']['NSExtensionPointIdentifier']
        if (identifier in extensions or ext['CFBundleShortVersionString'] != version['version']
                or ext['CFBundleVersion'] != str(version['build']) or
                subprocess.check_output(['lipo', '-archs', str(extension / ext['CFBundleExecutable'])],
                                        text=True).strip() != 'arm64'):
            raise SystemExit(f'iOS 扩展重复或版本、架构不匹配：{identifier}')
        extensions[identifier] = point
    if extensions != expected_extensions or info.get('NSSupportsLiveActivities') is not True:
        raise SystemExit('正式包没有完整包含锁屏歌词、主屏组件与分享扩展')
if 'audio' not in info.get('UIBackgroundModes', []):
    raise SystemExit('iOS 未声明后台音频')
architecture = subprocess.check_output(['lipo', '-archs', str(app / info['CFBundleExecutable'])], text=True).strip()
if architecture != 'arm64':
    raise SystemExit(f'预期 iPhone arm64，实际为 {architecture}')
output = root / 'build/lukmusic-ios'
output.mkdir(parents=True, exist_ok=True)
payload_root = root / 'build/lukmusic-ios-payload'
if payload_root.exists():
    raise SystemExit('临时 IPA 目录已存在，请核对后清理')
payload = payload_root / 'Payload'
payload.mkdir(parents=True)
ipa = output / f"LukMusic-{version['version']}-ios-arm64-unsigned.ipa"
try:
    shutil.copytree(app, payload / 'LukMusic.app', symlinks=True)
    subprocess.run(['ditto', '-c', '-k', '--keepParent', str(payload), str(ipa)], check=True)
finally:
    shutil.rmtree(payload_root)
record = {
    'name': 'LukMusic', 'version': version['version'], 'build': version['build'],
    'purpose': 'iPhone 界面与音源真机排查候选，音效尚未接入',
    'bundleId': info['CFBundleIdentifier'], 'minimumIOS': info['MinimumOSVersion'],
    'architecture': architecture, 'signedForDevice': False,
    'installation': '使用自己的 Apple 账户通过 AltStore Classic 重新签名安装',
    'sourceCommit': os.environ.get('GITHUB_SHA', ''),
    'simulator': {'device': os.environ.get('IOS_DEVICE_NAME', ''), 'runtime': os.environ.get('IOS_RUNTIME', '')},
    'dartDefines': defines,
    'acceptanceProfile': profile,
    'validation': {
        'nativeSandbox': 'passed', 'pcmTransport': 'not_run' if product_only else 'passed', 'dartRuntime': 'passed',
        'pcmStatefulLifecycle': 'failed' if product_only else 'pending', 'nativeAudioEffects': 'not_implemented',
        'appStartupAndSettings': 'passed', 'physicalDevice': 'pending',
        'sourceNetwork': {'outcome': network['outcome'], 'summary': network['summary']},
    },
    'ipa': ipa.name, 'sha256': hashlib.sha256(ipa.read_bytes()).hexdigest(),
}
if os.environ.get('IOS_PRODUCT_XCODE_VERSION'):
    acceptance_path = Path(os.environ['IOS_ACCEPTANCE_REPORT'])
    acceptance = json.loads(acceptance_path.read_text(encoding='utf-8'))
    record['toolchains'] = {
        'acceptance': acceptance['toolchain'],
        'product': {
            'runner': os.environ['IOS_PRODUCT_RUNNER'],
            'xcode': os.environ['IOS_PRODUCT_XCODE_VERSION'],
            'iphoneosSDK': os.environ['IOS_PRODUCT_IOS_SDK'],
        },
    }
    record['validation']['acceptanceEvidence'] = {
        'sourceCommit': acceptance['sourceCommit'],
        'profile': acceptance['profile'],
        'acceptanceSha256': hashlib.sha256(acceptance_path.read_bytes()).hexdigest(),
        'reportSha256': acceptance['reports'],
    }
if product_only:
    record['validation']['nativeSandboxScope'] = {
        'suite': 'RunnerTests/LxSandboxTests', 'passed': 9, 'failed': 0, 'skipped': 0,
    }
if args.verify_extensions:
    record['extensions'] = extensions
    if offline_sources:
        suites = ['LukSystemLyricsTests', 'LukShareFolderTests']
        expected = sum(len(re.findall(r'\bfunc test\w+\s*\(', (root / 'ios/RunnerTests' /
                       (suite + '.swift')).read_text(encoding='utf-8'))) for suite in suites)
        report = json.loads(Path(os.environ['IOS_SYSTEM_REPORT']).read_text(encoding='utf-8'))
        if expected < len(suites) or (report['totalTestCount'], report['passedTests'],
                                     report['failedTests'], report['skippedTests']) != (expected, expected, 0, 0):
            raise SystemExit('本次离线构建的系统集成测试报告不完整')
        record['validation']['systemFeatures'] = {'suites': suites, 'passed': expected, 'failed': 0, 'skipped': 0}
if offline_sources:
    record['purpose'] = '供本机注入音源后个人签名的 iPhone 产品基包'
    record['validation'].update({
        'appStartupAndSettings': 'not_run', 'pcmStatefulLifecycle': 'not_run', 'nativeAudioEffects': 'not_run',
    })
    if effects_evidence:
        record['validation']['nativeAudioEffectsEvidence'] = effects_evidence
elif product_only:
    record['validation']['pcmEvidence'] = {
        'currentRun': 'not_run', 'historicalEvidenceCountedAsCurrentPass': False,
        'knownRecoveryResult': 'failed', 'knownRecoveryRun': '48103964650',
        'legalSilence': 'pending', 'statefulDsp': 'pending',
        'note': '六项恢复对照及内容边界问题仍未解决；历史 PCM 通过记录不代表本次通过，生产尚未接入原生音效。',
    }
(output / 'LukMusic-iPhone-build.json').write_text(json.dumps(record, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
(output / 'LukMusic-iPhone-network.json').write_text(json.dumps(network, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
(output / 'SHA256SUMS').write_text(f"{record['sha256']}  {ipa.name}\n", encoding='utf-8')
print(f'已生成 {ipa.name}，需个人重签，真机验收待完成。')
