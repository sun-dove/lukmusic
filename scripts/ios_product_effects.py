"""核对离线产品构建引用的 Apple 音效运行和实际 Release 配置。"""

import argparse
import base64
from datetime import datetime, timedelta
import hashlib
import json
import math
import os
from pathlib import Path
import plistlib
import re
import shlex
import struct
import subprocess
import tempfile
from zipfile import ZipFile

from verify_ios_effects_runtime import SCENARIOS


REPOSITORY = 'sun-dove/lukmusic'
BRANCH = 'codex/iphone45-lyrics-47'
WORKFLOW = '.github/workflows/lukmusic-ios.yml'
ARTIFACT = 'LukMusic-iPhone-effects-diagnostics'
DEFINES = {'IK_IOS_EFFECTS': True, 'IK_CLEAR_IMPULSE_PREVIEW': True}
INPUTS = (
    'ios', 'lib', 'native/ik_spatial', 'native/ik_impulse', 'assets/audio-effects',
    'pubspec.yaml', 'pubspec.lock', 'scripts/prepare_ios_audio.py',
    'scripts/prepare_ios_effects.py', 'scripts/prepare_ios_effects_acceptance.py',
    'scripts/verify_ios_effects_runtime.py',
)
INPUT_SCHEMA = 2
PRODUCT_DISPLAY_INPUTS = (
    'ios/LukMusicWidgets/LukMusicWidgets.swift',
    'ios/README.md',
    'lib/video_app/ik/ik_version.dart',
)
REQUIRED_EFFECT_INPUTS = (
    'assets/audio-effects/AOSP-LICENSE',
    'ios/Runner.xcodeproj/project.pbxproj',
    'ios/Runner/LukLyricsTimeline.swift',
    'ios/Runner/LukSystemLyricsPlugin.swift',
    'ios/RunnerTests/LukMusicEffectsDspTests.mm',
    'ios/RunnerTests/LukMusicEffectsLifecycleTests.mm',
    'ios/RunnerTests/LukMusicPcmTapTests.swift',
    'ios/RunnerTests/LukShareFolderTests.swift',
    'ios/RunnerTests/LukSystemLyricsTests.swift',
    'ios/Shared/LukLyricsActivity.swift',
    'ios/acceptance/ios_audio_gate.dart',
    'ios/acceptance/ios_effects_bridge_test.dart',
    'ios/acceptance/ios_effects_runtime_gate.dart',
    'ios/acceptance/ios_effects_test.dart',
    'ios/acceptance/native_host.dart',
    'lib/features/player/data/impulse_audio_capability.dart',
    'lib/features/player/data/spatial_audio_capability.dart',
    'lib/video_app/ik/ik_audio_runtime.dart',
    'lib/video_app/ios/ios_audio_service.dart',
    'lib/video_app/ios/ios_effects_bridge.dart',
    'native/ik_impulse/data/Clear.wav',
    'native/ik_impulse/ik_impulse.cpp',
    'native/ik_spatial/ios/LukMusicIosEffectsSession.mm',
    'native/ik_spatial/prepare_ios.py',
    'pubspec.lock',
    'pubspec.yaml',
    'scripts/prepare_ios_audio.py',
    'scripts/prepare_ios_effects.py',
    'scripts/prepare_ios_effects_acceptance.py',
    'scripts/verify_ios_effects_runtime.py',
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def gate_definition(workflow):
    # 只取独立验收作业本身和全局编译环境；产品打包步骤在另一个作业中。
    sections = workflow.replace(b'\r\n', b'\n').split(b'\njobs:\n')
    require(len(sections) == 2, '工作流作业结构不唯一')
    parts = sections[1].split(b'  effects:\n')
    require(len(parts) == 2, '缺少唯一的独立音效作业')
    job = re.split(rb'(?m)^  [A-Za-z_][\w-]*:[ \t]*\n', parts[1], maxsplit=1)[0]
    job = re.sub(rb'(?m)^    if:[^\n]*\n', b'', job, count=1)
    require(b'    runs-on:' in job and b'    steps:' in job, '独立验收作业不完整')
    globals_ = re.findall(rb'(?ms)^(?:env|defaults):.*?(?=^[^\s#]|\Z)', sections[0])
    return b'\0'.join([job, *globals_])


def digest_entries(entries, workflow):
    selected = dict(entries)
    for path in PRODUCT_DISPLAY_INPUTS:
        require(selected.pop(path, None), f'缺少产品展示输入：{path}')
    require(all(path in selected for path in REQUIRED_EFFECT_INPUTS), '音效行为输入清单不完整')
    return hashlib.sha256(b'\0'.join([
        f'ios-effects-inputs-{INPUT_SCHEMA}'.encode(),
        *(selected[path] for path in sorted(selected)), gate_definition(workflow),
    ])).hexdigest()


def verify_scope_contract():
    paths = sorted(set(REQUIRED_EFFECT_INPUTS + PRODUCT_DISPLAY_INPUTS))
    entries = {
        path: b'100644 blob ' + hashlib.sha1(path.encode()).hexdigest().encode() + b'\t' + path.encode()
        for path in paths
    }
    workflow = (b'on:\n  workflow_dispatch:\n\njobs:\n  effects:\n    runs-on: macos-15-intel\n'
                b'    steps:\n      - run: verify\n  product:\n    runs-on: xcode-27\n')
    original = digest_entries(entries, workflow)
    for path in PRODUCT_DISPLAY_INPUTS:
        changed = dict(entries)
        changed[path] = changed[path].replace(b'blob ', b'blob 1', 1)
        require(digest_entries(changed, workflow) == original,
                f'产品展示路径错误地使独立音效报告失效：{path}')
    for path in REQUIRED_EFFECT_INPUTS:
        changed = dict(entries)
        changed[path] = changed[path].replace(b'blob ', b'blob 1', 1)
        require(digest_entries(changed, workflow) != original,
                f'音效行为路径没有使旧报告失效：{path}')
    require(digest_entries(entries, workflow.replace(b'macos-15-intel', b'xcode-27')) != original,
            '音效工作流工具链变化没有使旧报告失效')


def tree_digest(root, commit):
    require(re.fullmatch(r'[0-9a-f]{40}', commit), '音效提交标识不完整')
    verify_scope_contract()
    tree = subprocess.check_output(['git', 'ls-tree', '-r', '-z', commit, '--', *INPUTS], cwd=root)
    entries = {entry.split(b'\t', 1)[1].decode(): entry for entry in tree.split(b'\0') if entry}
    require(all(source in entries or any(path.startswith(source + '/') for path in entries)
                for source in INPUTS), '音效验证所需文件不完整')
    workflow = subprocess.check_output(['git', 'show', f'{commit}:{WORKFLOW}'], cwd=root)
    return digest_entries(entries, workflow)


def check_mp3_seek(report, commit):
    require(report.get('sourceCommit') == commit and report.get('complete') is True
            and report.get('passed') is True and report.get('reportError') is None,
            '独立 MP3 定位报告与提交或通过状态不符')
    evidence = report['evidence']
    require(evidence.get('scenario') == 'mp3-48000-playing-forward-backward-seek'
            and evidence.get('fixture') == 'assets/audio-effects/android-presets/probe-48000.mp3'
            and evidence.get('status') == 'passed' and evidence.get('error') is None
            and re.fullmatch(r'[0-9a-f]{32}', evidence.get('runId', ''))
            and evidence.get('toleranceFrames') == 1.5 and evidence.get('playbackErrors') == [],
            '独立 MP3 需要本次模拟器报告、已核验合成素材和 1.5 帧容差')
    intents, seeks = evidence['playingChanges'], evidence['seeks']
    require(isinstance(intents, list) and len(intents) == 1 and intents[0] is True
            and isinstance(seeks, list) and len(seeks) == 2
            and [step['targetUs'] for step in seeks] == [6000000, 250000],
            '独立 MP3 需要持续播放中先前进到 6 秒再退到 0.25 秒')
    measurements = []
    for step in seeks:
        before, after = step['before'], step['observed']
        previous, epoch = before['seekEpoch'], after['seekEpoch']
        require(type(previous) is int and type(epoch) is int and 0 <= previous < epoch
                and epoch == after['acknowledgedSeekEpoch'] == after['appliedSeekEpoch']
                and (not measurements or previous == measurements[-1]['seekEpoch']),
                '独立 MP3 前后定位的同代 PCM 证据不符')
        rate, first = after['sampleRate'], after['firstProcessedSeekTime']
        require(rate == 48000 and type(first) in (int, float) and math.isfinite(first) and first >= 0
                and before['playing'] is True and after['playing'] is True
                and after['processingState'] == 'ready' and after['positionUs'] >= step['targetUs'] + 100000
                and after['processedFrames'] >= 2048 and after.get('error') is None
                and after.get('processingError') is None, '独立 MP3 缺少 48 kHz 实际处理与播放推进')
        delta = (first - step['targetUs'] / 1000000) * rate
        require(abs(delta) <= 1.5 and step['frameError'] == delta,
                f"独立 MP3 目标 {step['targetUs']} µs 的实测首帧偏差为 {delta} 帧")
        measurements.append({'targetUs': step['targetUs'], 'previousSeekEpoch': previous, 'seekEpoch': epoch,
                             'sampleRate': rate, 'firstProcessedSeekTime': first, 'frameError': delta,
                             'processedFrames': after['processedFrames'], 'positionUs': after['positionUs'],
                             'playing': after['playing']})
    return {'scenario': evidence['scenario'], 'simulatorReportId': evidence['runId'],
            'toleranceFrames': 1.5, 'seeks': measurements}


def check_reports(root, archive, commit):
    def report(name):
        path = f'LukMusic-Effects-{name}.json'
        require(archive.namelist().count(path) == 1, f'诊断包需要唯一的 {path}')
        return json.loads(archive.read(path))

    expected = set()
    for suite, count in [('LukMusicEffectsDspTests', 7), ('LukMusicEffectsLifecycleTests', 9)]:
        source = (root / 'ios/RunnerTests' / (suite + '.mm')).read_text(encoding='utf-8')
        methods = re.findall(r'^- \(void\)(test\w+)\s*\{', source, re.M)
        require(len(methods) == len(set(methods)) == count, f'{suite} 的验收范围与预期不符')
        expected.update(f'{suite}/{name}' for name in methods)
    summary = report('summary')
    require('LukMusicEffectsLifecycleTests/testMP3ForwardBackwardSeekWithPlaybackIntentRestored' in expected,
            '原生生命周期用例缺少 MP3 恢复播放意图对照')
    totals = {'totalTestCount': len(expected), 'passedTests': len(expected), 'failedTests': 0,
              'skippedTests': 0, 'expectedFailures': 0}
    require(all(summary.get(key) == value for key, value in totals.items()) and
            not summary.get('testFailures'), '原生 16 项尚未全部通过')
    nodes = list(report('tests')['testNodes'])
    passed = []
    while nodes:
        node = nodes.pop()
        if node.get('nodeType') == 'Test Case':
            require(node.get('result') == 'Passed', '原生分项包含未通过用例')
            passed.append(node['nodeIdentifier'])
        nodes.extend(node.get('children', []))
    require(len(passed) == len(expected) and set(passed) == expected, '原生分项缺失或重复')
    runtime = report('Runtime')
    rows = runtime['entries']
    require(runtime.get('sourceCommit') == commit and runtime.get('complete') is True and
            runtime.get('passed') is True and runtime.get('playbackErrors') == [] and
            runtime.get('summary') == {'expected': 7, 'completed': 7, 'passed': 7} and
            len(rows) == len(SCENARIOS) == 7 and {row['scenario'] for row in rows} == SCENARIOS and
            all(row.get('status') == 'passed' and isinstance(row.get('evidence'), dict)
                for row in rows), '播放器七项的完整报告与提交或实际结果不符')
    mp3 = check_mp3_seek(report('MP3-Seek'), commit)
    mp3['reportSha256'] = hashlib.sha256(archive.read('LukMusic-Effects-MP3-Seek.json')).hexdigest()
    return {'nativeXCTest': sorted(passed), 'justAudio': sorted(SCENARIOS), 'mp3Seek': mp3}


def github(endpoint, *options):
    return ['gh', 'api', '--hostname', 'github.com', *options, f'repos/{REPOSITORY}/{endpoint}']


def prepare(root, run_id, output):
    require(re.fullmatch(r'[1-9][0-9]*', run_id), '需要明确的绿色 GitHub Run ID')
    require(os.environ.get('GITHUB_REPOSITORY') == REPOSITORY and
            os.environ.get('GITHUB_REF') == 'refs/heads/' + BRANCH, '只允许指定产品仓库与分支')
    product = os.environ['GITHUB_SHA']
    checkout = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    require(checkout == product, '当前产品 checkout 与 GitHub 提交不符')
    endpoint = f'actions/runs/{run_id}'
    run = json.loads(subprocess.check_output(github(endpoint)))
    require(str(run['id']) == run_id and run['head_repository']['full_name'] == REPOSITORY and
            run['event'] == 'workflow_dispatch' and run['head_branch'] == BRANCH and
            run['path'] == WORKFLOW and run['status'] == 'completed' and run['conclusion'] == 'success',
            '指定运行尚未在目标仓库、分支和工作流完成音效验收')
    commit = run['head_sha']
    digest = tree_digest(root, commit)
    require(digest == tree_digest(root, product), '音效验收输入与产品提交不同')
    attempt = int(run['run_attempt'])
    pages = json.loads(subprocess.check_output(
        github(f'{endpoint}/attempts/{attempt}/jobs?per_page=100', '--paginate', '--slurp')))
    jobs = [job for page in pages for job in page['jobs']]
    job_results = sorted((job['name'], job['conclusion']) for job in jobs)
    require(job_results in (
        [('effects', 'success'), ('ios', 'skipped')],
        [('effects', 'success'), ('ios', 'skipped'), ('ios-product-xcode27', 'skipped')],
    ), '指定运行不是通过的独立音效模式')
    pages = json.loads(subprocess.check_output(
        github(f'{endpoint}/artifacts?per_page=100', '--paginate', '--slurp')))
    matches = [item for page in pages for item in page['artifacts'] if item['name'] == ARTIFACT]
    require(len(matches) == 1 and matches[0]['expired'] is False, '缺少唯一可用的音效诊断包')
    artifact = matches[0]
    # rerun 的旧产物可能仍在同一 run 下。只有本次 effects 作业创建的包可以计入。
    effects_job = next(job for job in jobs if job['name'] == 'effects')
    started, created, completed = (
        datetime.fromisoformat(value.replace('Z', '+00:00')) for value in
        (effects_job['started_at'], artifact['created_at'], effects_job['completed_at']))
    require(started <= created < completed + timedelta(seconds=1), '诊断包不属于通过的作业尝试')
    with tempfile.TemporaryFile() as downloaded:
        subprocess.run(github(f"actions/artifacts/{int(artifact['id'])}/zip"),
                       stdout=downloaded, check=True)
        require(downloaded.tell() == artifact['size_in_bytes'], '诊断包长度不符')
        downloaded.seek(0)
        digest_bytes = hashlib.sha256()
        for chunk in iter(lambda: downloaded.read(1024 * 1024), b''):
            digest_bytes.update(chunk)
        sha = digest_bytes.hexdigest()
        require(artifact['digest'] == 'sha256:' + sha, '诊断包与 GitHub 摘要不符')
        with ZipFile(downloaded) as archive:
            scope = check_reports(root, archive, commit)
    proof = {'repository': REPOSITORY, 'workflow': WORKFLOW, 'branch': BRANCH,
             'runId': int(run_id), 'attempt': attempt, 'sourceCommit': commit, 'productCommit': product,
             'validatedInputsSchema': INPUT_SCHEMA, 'validatedInputsSha256': digest,
             'productDisplayInputs': list(PRODUCT_DISPLAY_INPUTS),
             'artifactId': artifact['id'],
             'artifactSha256': sha, 'scope': scope}
    output.mkdir(parents=True, exist_ok=False)
    baseline = json.loads((root / 'ios/lukmusic-defines.json').read_text(encoding='utf-8'))
    (output / 'dart-defines.json').write_text(json.dumps({**baseline, **DEFINES}) + '\n', encoding='utf-8')
    raw = (json.dumps(proof, ensure_ascii=False, indent=2) + '\n').encode()
    (output / 'evidence.json').write_bytes(raw)
    with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as stream:
        print('proof_sha256=' + hashlib.sha256(raw).hexdigest(), file=stream)


def image_class_names(binary, file_type, names):
    data = binary.read_bytes()
    magic = data[:4]
    if magic in (b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf'):
        require(struct.unpack_from('>I', data, 4)[0] == 1, f'{binary.name} 包含多个架构')
        wide = magic == b'\xca\xfe\xba\xbf'
        cpu, subtype, start, length = struct.unpack_from('>IIQQ' if wide else '>IIII', data, 8)
        require(cpu == 0x0100000c and (subtype & 0xffffff) in (0, 1) and
                start + length <= len(data), '无效的 arm64 切片')
        data = data[start:start + length]
    magic, cpu, subtype, kind, count, command_bytes, _, _ = struct.unpack_from('<8I', data)
    require((magic, cpu, kind) == (0xfeedfacf, 0x0100000c, file_type) and
            (subtype & 0xffffff) in (0, 1), f'{binary.name} 不是预期的 arm64 可装载镜像')
    segments, class_lists, platforms = [], [], []
    base = fixups = None
    offset = 32
    for _ in range(count):
        command, size = struct.unpack_from('<II', data, offset)
        require(size >= 8 and offset + size <= 32 + command_bytes <= len(data), 'Mach-O 命令越界')
        if command == 0x32:  # LC_BUILD_VERSION
            platforms.append(struct.unpack_from('<I', data, offset + 8)[0])
        elif command in (0x24, 0x25, 0x2f, 0x30):  # 较早的 LC_VERSION_MIN_* 命令
            platforms.append(2 if command == 0x25 else -1)
        elif command == 0x80000034:  # LC_DYLD_CHAINED_FIXUPS
            fixups = struct.unpack_from('<I', data, offset + 8)[0]
        elif command == 0x19:  # LC_SEGMENT_64
            vm, _, file_offset, length = struct.unpack_from('<4Q', data, offset + 24)
            segments.append((vm, file_offset, length))
            if data[offset + 8:offset + 24].rstrip(b'\0') == b'__TEXT':
                base = vm
            sections = struct.unpack_from('<I', data, offset + 64)[0]
            require(72 + 80 * sections <= size and file_offset + length <= len(data), 'Mach-O 段越界')
            for section in range(offset + 72, offset + 72 + 80 * sections, 80):
                if data[section:section + 16].rstrip(b'\0') in (b'__objc_classlist', b'__objc_nlclslist'):
                    class_lists.append(struct.unpack_from('<QQ', data, section + 32))
        offset += size
    require(platforms == [2] and base is not None, f'{binary.name} 不属于 iPhoneOS')
    possible = {name: name.encode() + b'\0' for name in names if name.encode() + b'\0' in data}
    if not possible:
        return set()

    formats = {}
    if fixups is not None:
        version, starts_offset = struct.unpack_from('<II', data, fixups)
        starts = fixups + starts_offset
        total = struct.unpack_from('<I', data, starts)[0]
        require(version == 0 and total <= len(segments), '不支持的 dyld 链式重定位头')
        for index in range(total):
            relative = struct.unpack_from('<I', data, starts + 4 + 4 * index)[0]
            if relative:
                formats[index] = struct.unpack_from('<H', data, starts + relative + 6)[0]

    def locate(address, length):
        for index, (vm, file_offset, file_length) in enumerate(segments):
            if 0 <= address - vm <= file_length - length:
                return file_offset + address - vm, formats.get(index)
        raise ValueError(f'{binary.name} 的 Objective-C 元数据指针越界')

    def pointer(address):
        pos, encoding = locate(address, 8)
        value = struct.unpack_from('<Q', data, pos)[0]
        if not value or encoding is None:
            return value
        # arm64 的本镜像重定位只取 target 与 high8；next 和 bind 不是地址位。
        require(encoding in (2, 6) and value >> 63 == 0, '不支持的 Objective-C 元数据重定位')
        target = value & ((1 << 36) - 1)
        high8 = ((value >> 36) & 255) << 56
        return (base if encoding == 6 else 0) + (target | high8)

    found = set()
    for start, length in class_lists:
        require(length % 8 == 0, '无效的 Objective-C 类定义表')
        for entry in range(start, start + length, 8):
            # __objc_classlist → class_t.data → class_ro_t.name；引用、协议和普通字符串不在这条路径上。
            read_only = pointer(pointer(entry) + 32) & ~7
            name_address = pointer(read_only + 24)
            if name_address:  # 部分 Swift 类的名称在运行时生成。
                pos, _ = locate(name_address, 1)
                found.update(name for name, value in possible.items() if data.startswith(value, pos))
    return found


def product_class_images(app):
    required = {'LukMusicJustAudioRegistry', 'LukMusicIosEffectsSession'}
    acceptance = 'LukMusicIosEffectsAcceptance'
    owners = {}
    frameworks = app / 'Frameworks'
    images = [(path, 6) for path in sorted(frameworks.rglob('*.dylib'))]
    bundle_root = app.resolve()
    for bundle in [app, *sorted(frameworks.rglob('*.framework'))]:
        info = (bundle / 'Info.plist').resolve(strict=True)
        require(info.is_relative_to(bundle_root), '包标识文件指向应用包外')
        executable = plistlib.loads(info.read_bytes())['CFBundleExecutable']
        require(executable and Path(executable).name == executable, '无效的包内可执行文件名')
        images.append((bundle / executable, 2 if bundle == app else 6))
    for binary, kind in images:
        require(binary.resolve(strict=True).is_relative_to(bundle_root), '可执行镜像指向应用包外')
        classes = image_class_names(binary, kind, required | {acceptance})
        require(acceptance not in classes, f'{binary.name} 含验收专用类')
        for name in classes:
            require(name not in owners, f'音效类重复定义：{name}')
            owners[name] = binary.relative_to(app).as_posix()
    require(owners.keys() == required, '产品二进制缺少原生音效类定义')
    return owners


def check_release_macros(settings):
    fft = 'FFTCONVOLVER_DONT_USE_SSE'
    found = False
    for key in ('GCC_PREPROCESSOR_DEFINITIONS', 'OTHER_CFLAGS', 'OTHER_CPLUSPLUSFLAGS'):
        raw = settings.get(key, '')
        tokens = shlex.split(raw) if isinstance(raw, str) else raw
        require(isinstance(tokens, list) and all(isinstance(token, str) for token in tokens),
                f'{key} 不是有效的编译参数')
        # Clang 支持把预处理器参数附于 -Wp, 或逐个用 -Xpreprocessor 转发。
        args = iter(part for token in tokens for part in
                    (token[4:].split(',') if token.startswith('-Wp,') else [token])
                    if part not in ('-Xpreprocessor', '-Xclang'))
        for arg in args:
            option = arg[:2]
            if option in ('-D', '-U'):
                definition = arg[2:].strip() or next(args, '')
                require(definition, '预处理器参数缺少宏名')
            elif key == 'GCC_PREPROCESSOR_DEFINITIONS':
                option, definition = '-D', arg
            else:
                continue
            name = definition.partition('=')[0].partition('(')[0]
            require(option != '-D' or name != 'LUKMUSIC_EFFECTS_ACCEPTANCE', 'Release 定义了验收宏')
            if name == fft:
                require(option == '-D' and definition == fft + '=1', 'Release 的 FFT 宏冲突或被取消')
                found = True
    require(found, 'Release 缺少产品音效 FFT 编译配置')


def release_record(root, app, directory):
    raw = (directory / 'evidence.json').read_bytes()
    require(hashlib.sha256(raw).hexdigest() == os.environ.get('IOS_EFFECTS_PROOF_SHA256'),
            '打包时的音效证据与本作业已审核结果不同')
    proof = json.loads(raw)
    product = os.environ.get('GITHUB_SHA', '')
    source = proof.get('sourceCommit', '')
    digest = tree_digest(root, source)
    require(str(proof['runId']) == os.environ.get('IOS_PRODUCT_EFFECTS_RUN') and
            proof.get('productCommit') == product and
            proof.get('validatedInputsSchema') == INPUT_SCHEMA and
            proof.get('validatedInputsSha256') == digest == tree_digest(root, product) and
            proof.get('productDisplayInputs') == list(PRODUCT_DISPLAY_INPUTS),
            '音效报告来源提交、精确输入范围或产品源码不匹配')
    baseline = json.loads((root / 'ios/lukmusic-defines.json').read_text(encoding='utf-8'))
    defines = json.loads((directory / 'dart-defines.json').read_text(encoding='utf-8'))
    require(defines == {**baseline, **DEFINES}, '音效产品 define 与基础配置不符')
    config = (root / 'ios/Flutter/Generated.xcconfig').read_text(encoding='utf-8')
    values = re.findall(r'^DART_DEFINES=(.+)$', config, re.M)
    require(len(values) == 1, '缺少唯一的 Flutter 编译参数记录')
    flags = [base64.b64decode(value, validate=True).decode() for value in values[0].strip().split(',')]
    expected = {f'{key}={json.dumps(value) if isinstance(value, bool) else value}'
                for key, value in defines.items()}
    actual = [item for item in flags if item.startswith('IK_')]
    require(len(actual) == len(expected) and set(actual) == expected, '实际 Release 的 Dart define 不符')
    settings = json.loads(subprocess.check_output([
        'xcodebuild', '-project', 'ios/Pods/Pods.xcodeproj', '-target', 'just_audio',
        '-configuration', 'Release', '-sdk', 'iphoneos', '-showBuildSettings', '-json'], cwd=root))
    require(len(settings) == 1 and settings[0]['target'] == 'just_audio', '缺少插件 Release 配置')
    check_release_macros(settings[0]['buildSettings'])
    images = product_class_images(app)
    return defines, {**proof, 'outcome': 'passed', 'justAudioVersion': '0.9.46',
                     'pluginSource': '.ik-packages/just_audio', 'nativeAcceptanceHarness': False,
                     'nativeClassImages': images}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run-id', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    prepare(Path(__file__).resolve().parents[1], args.run_id, args.output)
