"""在 Xcode 26.2 模拟器验收和 Xcode 27 iPhone 构建之间传递验收证据。"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess


ROOT = Path(__file__).resolve().parents[1]
VERSION_FILE = ROOT / 'lukmusic-version.json'
SYSTEM_SUITES = ('LukSystemLyricsTests.swift', 'LukShareFolderTests.swift')


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8'))


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for block in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def system_test_count():
    count = sum(len(re.findall(r'\bfunc test\w+\s*\(',
                               (ROOT / 'ios/RunnerTests' / name).read_text(encoding='utf-8')))
                for name in SYSTEM_SUITES)
    require(count >= len(SYSTEM_SUITES), '系统歌词与分享 XCTest 源码缺少测试。')
    return count


def expected_reports(profile):
    if profile == 'product-offline':
        return {'sandbox-summary.json', 'system-summary.json'}
    if profile == 'product-only':
        return {'sandbox-summary.json', 'network-report.json'}
    if profile == 'full':
        return {'native-summary.json', 'network-report.json'}
    raise SystemExit('不支持的 iOS 验收配置。')


def collect_reports(profile, source):
    if profile == 'product-offline':
        return {'sandbox-summary.json': source / 'LukMusic-XCTest-summary.json',
                'system-summary.json': source / 'LukMusic-System.json'}
    if profile == 'product-only':
        return {'sandbox-summary.json': source / 'LukMusic-XCTest-summary.json',
                'network-report.json': source / 'LukMusic-Network.json'}
    return {'native-summary.json': source / 'LukMusic-XCTest-summary.json',
            'network-report.json': source / 'LukMusic-Network.json'}


def check_report(profile, name, path):
    report = read_json(path)
    if name == 'sandbox-summary.json':
        expected = {'totalTestCount': 9, 'passedTests': 9, 'failedTests': 0,
                    'skippedTests': 0, 'expectedFailures': 0}
        require(all(report.get(key) == value for key, value in expected.items()),
                'XCTest 沙箱报告没有完整通过九项。')
    elif name == 'system-summary.json':
        count = system_test_count()
        require(report.get('totalTestCount') == count and report.get('passedTests') == count and
                report.get('failedTests') == 0 and report.get('skippedTests') == 0,
                '系统歌词与分享 XCTest 报告没有完整通过。')
    elif name == 'native-summary.json':
        require(report.get('totalTestCount', 0) > 0 and report.get('failedTests') == 0 and
                report.get('expectedFailures') == 0,
                '完整原生 XCTest 报告未通过。')
    elif name == 'network-report.json':
        require(report.get('complete') is True and report.get('outcome') in ('passed', 'degraded'),
                'iOS 音源网络报告不完整。')


def create(args):
    profile = os.environ.get('IOS_ACCEPTANCE_PROFILE', '')
    require(profile == args.profile, '待导出的验收 profile 与工作流设置不符。')
    source = Path(os.environ['RUNNER_TEMP'])
    reports = collect_reports(profile, source)
    require(set(reports) == expected_reports(profile), '验收报告清单与 profile 不符。')

    gates = {'runtime': os.environ.get('IOS_RUNTIME_GATE_PASSED') == '1'}
    if profile == 'product-offline':
        gates.update(sandbox=os.environ.get('IOS_SANDBOX_GATE_PASSED') == '1',
                     system=os.environ.get('IOS_SYSTEM_REPORT') == str(reports['system-summary.json']))
    elif profile == 'product-only':
        gates.update(sandbox=os.environ.get('IOS_SANDBOX_GATE_PASSED') == '1',
                     app=os.environ.get('IOS_APP_GATE_PASSED') == '1',
                     network=os.environ.get('IOS_NETWORK_REPORT') == str(reports['network-report.json']))
    else:
        gates.update(native=os.environ.get('IOS_NATIVE_GATE_PASSED') == '1',
                     app=os.environ.get('IOS_APP_GATE_PASSED') == '1',
                     network=os.environ.get('IOS_NETWORK_REPORT') == str(reports['network-report.json']))
    require(all(gates.values()), '当前工作流并未通过该 profile 所需的全部验收门。')

    args.output.mkdir(parents=True, exist_ok=False)
    report_hashes = {}
    for name, original in reports.items():
        require(original.is_file(), f'缺少验收报告 {original.name}。')
        check_report(profile, name, original)
        copied = args.output / name
        shutil.copyfile(original, copied)
        report_hashes[name] = sha256(copied)

    version = read_json(VERSION_FILE)
    xcode = subprocess.check_output(['xcodebuild', '-version'], text=True)
    require(re.search(r'^Xcode 26\.2$', xcode, re.MULTILINE), '模拟器验收必须使用固定的 Xcode 26.2。')
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version'], text=True).strip()
    require(sdk.startswith('26.'), '模拟器验收没有使用 iOS 26 SDK。')
    metadata = {
        'schemaVersion': 1,
        'sourceCommit': os.environ['GITHUB_SHA'],
        'version': version['version'],
        'build': version['build'],
        'profile': profile,
        'toolchain': {'runner': 'macos-15-intel', 'xcode': '26.2', 'simulatorSDK': sdk},
        'simulator': {'name': os.environ.get('IOS_DEVICE_NAME', ''),
                      'runtime': os.environ.get('IOS_RUNTIME', '')},
        'gates': gates,
        'reports': report_hashes,
    }
    (args.output / 'acceptance.json').write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def verify(args):
    metadata = read_json(args.directory / 'acceptance.json')
    version = read_json(VERSION_FILE)
    toolchain = metadata.get('toolchain', {})
    require(metadata.get('schemaVersion') == 1 and
            metadata.get('sourceCommit') == args.expected_head == os.environ['GITHUB_SHA'] and
            metadata.get('version') == version['version'] and metadata.get('build') == version['build'] and
            metadata.get('profile') == args.profile and
            toolchain.get('runner') == 'macos-15-intel' and toolchain.get('xcode') == '26.2' and
            toolchain.get('simulatorSDK', '').startswith('26.') and
            metadata.get('simulator', {}).get('name') and metadata.get('simulator', {}).get('runtime'),
            '模拟器验收报告与本次 Xcode 27 产品构建的提交、版本或工具链不符。')
    reports = metadata.get('reports', {})
    require(set(reports) == expected_reports(args.profile), '验收证据的报告成员与 profile 不符。')
    for name, expected_hash in reports.items():
        path = args.directory / name
        require(path.is_file() and re.fullmatch(r'[0-9a-f]{64}', expected_hash or '') and
                sha256(path) == expected_hash, f'验收报告摘要不符：{name}。')
        check_report(args.profile, name, path)

    gate_names = {'runtime'}
    if args.profile == 'product-offline':
        gate_names.update(('sandbox', 'system'))
    elif args.profile == 'product-only':
        gate_names.update(('sandbox', 'app', 'network'))
    else:
        gate_names.update(('native', 'app', 'network'))
    gates = metadata.get('gates', {})
    require(set(gates) == gate_names and all(value is True for value in gates.values()),
            '来源作业的验收门没有全部通过。')
    env_file = Path(os.environ['GITHUB_ENV'])
    lines = ['IOS_ACCEPTANCE_PROFILE=' + args.profile,
             'IOS_ACCEPTANCE_TOOLCHAIN_RUNNER=macos-15-intel',
             'IOS_ACCEPTANCE_TOOLCHAIN_XCODE=26.2',
             'IOS_ACCEPTANCE_REPORT=' + str(args.directory / 'acceptance.json'),
             'IOS_RUNTIME_GATE_PASSED=1']
    if args.profile in ('product-offline', 'product-only'):
        lines.extend(['IOS_SANDBOX_GATE_PASSED=1',
                      'IOS_SANDBOX_REPORT=' + str(args.directory / 'sandbox-summary.json')])
    else:
        lines.append('IOS_NATIVE_GATE_PASSED=1')
    if args.profile == 'product-offline':
        lines.append('IOS_SYSTEM_REPORT=' + str(args.directory / 'system-summary.json'))
    elif args.profile in ('product-only', 'full'):
        lines.extend(['IOS_APP_GATE_PASSED=1',
                      'IOS_NETWORK_REPORT=' + str(args.directory / 'network-report.json')])
    with env_file.open('a', encoding='utf-8') as output:
        output.write('\n'.join(lines) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    create_parser = commands.add_parser('create')
    create_parser.add_argument('--profile', choices=('full', 'product-only', 'product-offline'), required=True)
    create_parser.add_argument('--output', type=Path, required=True)
    create_parser.set_defaults(run=create)
    verify_parser = commands.add_parser('verify')
    verify_parser.add_argument('--directory', type=Path, required=True)
    verify_parser.add_argument('--expected-head', required=True)
    verify_parser.add_argument('--profile', choices=('full', 'product-only', 'product-offline'), required=True)
    verify_parser.set_defaults(run=verify)
    args = parser.parse_args()
    args.run(args)


if __name__ == '__main__':
    main()
