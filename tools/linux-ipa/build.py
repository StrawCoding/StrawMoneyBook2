#!/usr/bin/env python3
"""Builds an UNSIGNED release IPA of the test app on Linux, with xtool instead of Xcode.

`flutter build ios` only runs on macOS, so this does its steps one by one. See README.md here for
what has to be installed, how gen_snapshot is built, and how the result differs from an Xcode build.

    GEN_SNAPSHOT=/path/to/gen_snapshot python3 tools/linux-ipa/build.py WORK_DIR
"""
import json, os, pathlib, plistlib, re, shutil, subprocess, sys, urllib.request, zipfile

REPO = pathlib.Path(__file__).resolve().parents[2]
XTOOL_ENV = pathlib.Path(os.environ.get('XTOOL_ENV', '/mnt/data/tmp/xtool-env'))
XTOOL = XTOOL_ENV / 'xtool2/xtool'
TOOLCHAIN = XTOOL_ENV / 'swift/usr/bin'
# The linker xtool itself uses; the Swift toolchain's lld cannot read the iOS SDK.
LINKER = pathlib.Path(os.path.expanduser('~/.config/xtool/components/darwin-toolchain/bin/ld64.lld'))
SDK = pathlib.Path(os.environ.get('IOS_SDK', os.path.expanduser(
    '~/.config/xtool/components/xcode/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk')))
FLUTTER = pathlib.Path(shutil.which('flutter') or sys.exit('flutter is not on PATH')).resolve().parents[1]
GEN_SNAPSHOT = pathlib.Path(os.environ.get('GEN_SNAPSHOT') or sys.exit('set GEN_SNAPSHOT (see README.md)')).resolve()
WORK = pathlib.Path(sys.argv[1]).resolve()
MIN_IOS = '15.0'
ENV = dict(os.environ, PATH=f'{TOOLCHAIN}:{XTOOL_ENV}/bin:{os.environ["PATH"]}', TMPDIR=str(WORK / 'tmp'))


def run(*args, cwd=REPO):
    args = [str(a) for a in args]
    print('+', ' '.join(args), flush=True)
    subprocess.run(args, cwd=cwd, env=ENV, check=True)


def fresh(path):
    shutil.rmtree(path, ignore_errors=True)
    path.mkdir(parents=True)
    return path


def write_plist(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, 'wb') as f:
        plistlib.dump(value, f)


def xcconfig():
    text = (REPO / 'ios/Flutter/AppIdentity.xcconfig').read_text()
    return dict(re.findall(r'^(\w+)\s*=\s*(.+?)\s*$', text, re.M))


def engine_framework():
    """The official release Flutter.xcframework for exactly this SDK's engine."""
    revision = (FLUTTER / 'bin/cache/engine.stamp').read_text().strip()
    engine = WORK / 'engine' / revision
    if not (engine / 'Flutter.xcframework').exists():
        engine.mkdir(parents=True, exist_ok=True)
        archive = engine / 'artifacts.zip'
        urllib.request.urlretrieve(
            f'https://storage.googleapis.com/flutter_infra_release/flutter/{revision}/ios-release/artifacts.zip', archive)
        with zipfile.ZipFile(archive) as z:
            z.extractall(engine, [n for n in z.namelist() if n.startswith('Flutter.xcframework/')])
    return engine / 'Flutter.xcframework'


def kernel():
    """The whole-program AOT kernel, made by the Flutter tool itself."""
    shutil.rmtree(REPO / '.dart_tool/flutter_build', ignore_errors=True)
    run('flutter', 'assemble', f'--output={WORK}/assemble', '-dTargetPlatform=ios', '-dIosArchs=arm64',
        '-dBuildMode=release', '-dTargetFile=lib/main.dart', f'-dSdkRoot={SDK}', '-dTreeShakeIcons=false',
        'kernel_snapshot_program')
    [dill] = (REPO / '.dart_tool/flutter_build').glob('*/app.dill')
    return dill


def native_assets(frameworks):
    """What the objective_c package's build hook would do on a Mac (path_provider needs it).
    Any other package with a build hook stops the build rather than being silently left out."""
    config = json.loads((REPO / '.dart_tool/package_config.json').read_text())
    hooked = {}
    for package in config['packages']:
        uri = package['rootUri']
        root = pathlib.Path(uri[len('file://'):]) if uri.startswith('file://') else (REPO / '.dart_tool' / uri).resolve()
        if (root / 'hook/build.dart').exists():
            hooked[package['name']] = root
    if set(hooked) - {'objective_c'}:
        sys.exit(f'packages with build hooks this script cannot build: {sorted(set(hooked) - {"objective_c"})}')
    if not hooked:
        return {}
    source = hooked['objective_c'] / 'src'
    binary = fresh(frameworks / 'objective_c.framework') / 'objective_c'
    flags = ['-target', f'arm64-apple-ios{MIN_IOS}', '-isysroot', SDK]
    objects = []
    for i, file in enumerate(sorted([*source.rglob('*.c'), *source.rglob('*.m')])):
        extra = ['-x', 'objective-c', '-fobjc-arc'] if file.suffix == '.m' else []
        objects.append(fresh(WORK / f'objc/{i}') / (file.stem + '.o'))
        run(TOOLCHAIN / 'clang', *flags, *extra, '-fpic', '-O2', '-I', source, '-c', file, '-o', objects[-1])
    run(TOOLCHAIN / 'clang', *flags, f'--ld-path={LINKER}', '-mlinker-version=907', '-shared', '-undefined', 'dynamic_lookup', '-framework', 'Foundation',
        '-install_name', '@rpath/objective_c.framework/objective_c', *objects, '-o', binary)
    write_plist(binary.parent / 'Info.plist', {
        'CFBundleDevelopmentRegion': 'en', 'CFBundleExecutable': 'objective_c',
        'CFBundleIdentifier': 'io.flutter.flutter.native-assets.objective-c', 'CFBundleInfoDictionaryVersion': '6.0',
        'CFBundleName': 'objective_c', 'CFBundlePackageType': 'FMWK', 'CFBundleShortVersionString': '1.0',
        'CFBundleVersion': '1.0', 'MinimumOSVersion': MIN_IOS})
    return {'package:objective_c/objective_c.dylib': ['absolute', 'objective_c.framework/objective_c']}


def app_framework(dill, frameworks, native):
    """App.framework: the AOT snapshot and flutter_assets."""
    framework = fresh(frameworks / 'App.framework')
    run(GEN_SNAPSHOT, '--deterministic', '--snapshot_kind=app-aot-macho-dylib', f'--macho={framework}/App',
        f'--macho-min-os-version={MIN_IOS}', '--macho-rpath=@executable_path/Frameworks,@loader_path/Frameworks',
        '--macho-install-name=@rpath/App.framework/App', dill)
    info = plistlib.loads((REPO / 'ios/Flutter/AppFrameworkInfo.plist').read_bytes())
    write_plist(framework / 'Info.plist', dict(info, MinimumOSVersion=MIN_IOS))

    assets = framework / 'flutter_assets'
    run('flutter', 'build', 'bundle', '--release', f'--asset-dir={assets}')
    (assets / '.last_build_id').unlink(missing_ok=True)
    # The bundle command builds for Android; redo the two things that depend on the platform.
    (assets / 'NativeAssetsManifest.json').write_text(json.dumps(
        {'format-version': [1, 0, 0], 'native-assets': {'ios_arm64': native}}, separators=(',', ':')))
    compile_shaders(assets)


def compile_shaders(assets):
    impellerc = FLUTTER / 'bin/cache/artifacts/engine/linux-x64/impellerc'
    material = FLUTTER / 'packages/flutter/lib/src'
    config = json.loads((REPO / '.dart_tool/package_config.json').read_text())
    roots = {p['name']: pathlib.Path(p['rootUri'].removeprefix('file://')) for p in config['packages']}
    for output in sorted(assets.rglob('*.frag')):
        name = output.relative_to(assets).as_posix()
        if name.startswith('packages/'):
            _, package, rest = name.split('/', 2)
            source = roots[package] / 'lib' / rest
        else:
            source = next(p for p in (material / 'material/shaders' / output.name,
                                      material / 'widgets/shaders' / output.name) if p.exists())
        run(impellerc, '--runtime-stage-metal', '--iplr', f'--sl={output}', f'--spirv={WORK}/tmp/{output.name}.spirv',
            f'--input={source}', '--input-type=frag', f'--include={source.parent}',
            f'--include={impellerc.parent}/shader_lib')


def plugins():
    """The iOS plugins that have native code, as SwiftPM packages."""
    listed = json.loads((REPO / '.flutter-plugins-dependencies').read_text())['plugins']['ios']
    found = {}
    for plugin in listed:
        if not plugin.get('native_build', True):
            continue
        name, root = plugin['name'], pathlib.Path(plugin['path'])
        folder = next((root / d / name for d in ('ios', 'darwin') if (root / d / name / 'Package.swift').exists()), None)
        if folder is None:
            sys.exit(f'{name} has native code but no Swift package')
        found[name] = folder
    return found


def swift_package(xcframework, identity):
    """A SwiftPM package around the repo's iOS sources, in place of the Xcode project."""
    pkg = WORK / 'pkg'
    for stale in ('Packages', 'Sources', 'xtool'):
        shutil.rmtree(pkg / stale, ignore_errors=True)
    flutter = pkg / 'Packages/FlutterFramework'
    shutil.copytree(xcframework, flutter / 'Flutter.xcframework')
    (flutter / 'Package.swift').write_text('''// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "FlutterFramework",
  products: [.library(name: "FlutterFramework", targets: ["Flutter"])],
  targets: [.binaryTarget(name: "Flutter", path: "Flutter.xcframework")])
''')
    found = plugins()
    for name, folder in found.items():
        shutil.copytree(folder, pkg / 'Packages' / name)

    runner = fresh(pkg / 'Sources/Runner')
    for source in ('Native.swift', 'SystemUI.swift', 'NativeViews.swift'):
        shutil.copy(REPO / 'ios/Runner' / source, runner)
    app_delegate = (REPO / 'ios/Runner/AppDelegate.swift').read_text()
    (runner / 'AppDelegate.swift').write_text('import Registrant\n' + app_delegate)
    # Linux has no ibtool, so there is no Main.storyboard: the window and engine are made in code.
    scene = (REPO / 'ios/Runner/SceneDelegate.swift').read_text()
    call = '    super.scene(scene, willConnectTo: session, options: connectionOptions)\n'
    assert scene.count(call) == 1, 'SceneDelegate changed; update this script'
    scene = scene.replace(call, '''    if let windowScene = scene as? UIWindowScene {
      let engine = FlutterEngine(name: "main")
      engine.run()
      GeneratedPluginRegistrant.register(with: engine)
      Native.shared.register(engine.binaryMessenger)
      NativeViews.register(engine)
      let window = UIWindow(windowScene: windowScene)
      window.rootViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
      self.window = window
      window.makeKeyAndVisible()
    }
''' + call)
    (runner / 'SceneDelegate.swift').write_text('import Registrant\n' + scene)
    registrant = fresh(pkg / 'Sources/Registrant')
    (registrant / 'include').mkdir()
    shutil.copy(REPO / 'ios/Runner/GeneratedPluginRegistrant.m', registrant)
    shutil.copy(REPO / 'ios/Runner/GeneratedPluginRegistrant.h', registrant / 'include')
    shutil.copytree(REPO / 'ios/Widget', pkg / 'Sources/SMBWidget', ignore=shutil.ignore_patterns('*.entitlements', '*.plist'))

    products = ',\n      '.join(f'.product(name: "{n.replace("_", "-")}", package: "{n}")' for n in found)
    packages = ',\n    '.join(f'.package(name: "{n}", path: "Packages/{n}")' for n in ['FlutterFramework', *found])
    flutter_product = '.product(name: "FlutterFramework", package: "FlutterFramework")'
    (pkg / 'Package.swift').write_text(f'''// swift-tools-version: 6.0
import PackageDescription
let package = Package(
  name: "SMB2FlutterTest",
  platforms: [.iOS(.v15)],
  products: [.library(name: "Runner", targets: ["Runner"]), .library(name: "SMBWidget", targets: ["SMBWidget"])],
  dependencies: [{packages}],
  targets: [
    .target(name: "SMBWidget"),
    .target(name: "Registrant", dependencies: [{flutter_product},
      {products}]),
    .target(name: "Runner", dependencies: ["Registrant", {flutter_product}]),
  ],
  swiftLanguageModes: [.v5])
''')
    version, build = re.search(r'^version:\s*([\d.]+)\+(\d+)', (REPO / 'pubspec.yaml').read_text(), re.M).groups()
    bundle_id = identity['SMB_BUNDLE_ID']
    # Nothing here is signed with entitlements, so the iCloud container and shared keychain group
    # are left empty and the app treats them as unavailable.
    values = dict(identity, DEVELOPMENT_LANGUAGE='zh-Hant', EXECUTABLE_NAME='Runner', PRODUCT_MODULE_NAME='Runner',
                  PRODUCT_BUNDLE_IDENTIFIER=bundle_id, FLUTTER_BUILD_NAME=version, FLUTTER_BUILD_NUMBER=build)

    def expand(node):
        if isinstance(node, dict):
            return {k: expand(v) for k, v in node.items()}
        if isinstance(node, list):
            return [expand(v) for v in node]
        return re.sub(r'\$\((\w+)\)', lambda m: values[m[1]], node) if isinstance(node, str) else node

    source = plistlib.loads((REPO / 'ios/Runner/Info.plist').read_bytes())
    source.update(SMBICloudContainer='', SMBKeychainGroup='', UILaunchScreen={})
    del source['UIMainStoryboardFile'], source['UILaunchStoryboardName']
    for scenes in source['UIApplicationSceneManifest']['UISceneConfigurations'].values():
        for configuration in scenes:
            del configuration['UISceneStoryboardFile']
    write_plist(pkg / 'Info.plist', expand(source))
    values.update(PRODUCT_NAME='SMBWidget', EXECUTABLE_NAME='SMBWidget', PRODUCT_BUNDLE_IDENTIFIER=bundle_id + '.widget',
                  MARKETING_VERSION=version, CURRENT_PROJECT_VERSION=build)
    widget = plistlib.loads((REPO / 'ios/Widget/Info.plist').read_bytes())
    widget['SMBKeychainGroup'] = ''
    write_plist(pkg / 'Widget-Info.plist', expand(widget))
    (pkg / 'xtool.yml').write_text(f'''version: 1
bundleID: {bundle_id}
product: Runner
infoPath: Info.plist
extensions:
  - product: SMBWidget
    infoPath: Widget-Info.plist
''')
    return pkg, version


def icons(app):
    car = fresh(WORK / 'car')
    run(XTOOL, '_emulate', 'actool', '--compile', car, '--platform', 'iphoneos', '--minimum-deployment-target', MIN_IOS,
        '--app-icon', 'AppIcon', '--output-partial-info-plist', car / 'partial.plist', REPO / 'ios/Runner/Assets.xcassets')
    for file in car.iterdir():
        if file.name != 'partial.plist':
            shutil.copy(file, app)
    return plistlib.loads((car / 'partial.plist').read_bytes())


def check_snapshot(app):
    """The engine refuses to start a snapshot made by a different VM version or configuration."""
    snapshot = (app / 'Frameworks/App.framework/App').read_bytes()
    engine = (app / 'Frameworks/Flutter.framework/Flutter').read_bytes()
    match = re.search(rb'([0-9a-f]{32})(product [ -~]+)', snapshot)
    assert match, 'no AOT snapshot header in App.framework'
    version, features = match[1].decode(), match[2].decode()
    print(f'snapshot version {version}\nsnapshot features {features}')
    assert match[1] in engine, 'the snapshot version is not the one in Flutter.framework'
    assert {'product', 'arm64', 'ios', 'no-compressed-pointers'} <= set(features.split()), 'wrong target'


def main():
    for needed in (XTOOL, TOOLCHAIN / 'clang', LINKER, SDK, GEN_SNAPSHOT):
        if not needed.exists():
            sys.exit(f'missing: {needed}')
    (WORK / 'tmp').mkdir(parents=True, exist_ok=True)
    run('flutter', 'pub', 'get')
    # Never package anything that could reach the shipping app's data.
    run('flutter', 'test', 'test/identity_test.dart', 'test/card_periods_test.dart')
    identity = xcconfig()
    frameworks = fresh(WORK / 'frameworks')
    xcframework = engine_framework()
    dill = kernel()
    app_framework(dill, frameworks, native_assets(frameworks))
    pkg, version = swift_package(xcframework, identity)
    run(XTOOL, 'dev', 'build', '-c', 'release', cwd=pkg)

    payload = fresh(WORK / 'ipa/Payload')
    app = payload / 'Runner.app'
    shutil.copytree(pkg / 'xtool/Runner.app', app, symlinks=True)
    for framework in frameworks.iterdir():
        shutil.copytree(framework, app / 'Frameworks' / framework.name)
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    info.pop('CFBundleIconFile', None)
    info.update(icons(app))
    write_plist(app / 'Info.plist', info)
    widget = app / 'PlugIns/SMBWidget.appex/Info.plist'
    write_plist(widget, dict(plistlib.loads(widget.read_bytes()),
                             CFBundleIdentifier=identity['SMB_BUNDLE_ID'] + '.widget'))
    # xtool's seals no longer match the files; whoever installs this signs it again.
    for seal in [s for s in app.rglob('_CodeSignature') if s.parent.name != 'Flutter.framework']:
        shutil.rmtree(seal)
    check_snapshot(app)
    ipa = WORK / f'StrawMB-test-{version}-unsigned.ipa'
    ipa.unlink(missing_ok=True)
    run('zip', '-qry', ipa, 'Payload', cwd=payload.parent)
    print(f'UNSIGNED IPA (not tested on a device): {ipa} {ipa.stat().st_size} bytes')


main()
