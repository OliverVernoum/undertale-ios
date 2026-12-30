#!/usr/bin/env python3
"""Regenerates Undertale.xcodeproj from Engine/sources.txt and App/. Run from the project root after adding files."""
import hashlib, json, os, pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
os.chdir(root)

def uid(s): return hashlib.md5(s.encode()).hexdigest()[:24].upper()
def q(s): return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'
def lst(items): return '(' + ' '.join(i + ',' for i in items) + ')'

section, files, incs, defs = 'files', [], [], []
for line in pathlib.Path('Engine/sources.txt').read_text().splitlines():
    line = line.strip()
    if not line or line.startswith('#'): continue
    if line.startswith('['): section = line.strip('[]'); continue
    {'files': files, 'include': incs, 'defines': defs}[section].append(line)
missing = [f for f in files if not pathlib.Path('Engine', f).is_file()] + [i for i in incs if not pathlib.Path('Engine', i).is_dir()]
assert not missing, missing

swift = sorted(str(p) for p in pathlib.Path('App').rglob('*.swift') if 'Tests' not in p.parts)
tests = ['App/Controls/Tests/KeyQueueTests.swift', 'App/Controls/KeyQueue.swift',
         'App/Controls/Tests/GameTests.swift', 'App/Shell/Game.swift', 'App/Shell/SaveSummary.swift',
         'App/Shell/DojoRecords.swift', 'App/Shell/UpdateInfo.swift', 'App/Shell/UpdatePack.swift', 'App/Shell/Awards.swift', 'App/Shell/IpaIcon.swift', 'App/Shell/Wardrobe.swift', 'App/Shell/Challenge.swift', 'App/Shell/Moods.swift']
other = ['App/Info.plist', 'App/Shell/Undertale-Bridging-Header.h', 'Engine/src/ios/bs_bridge.h']
TYPES = {'.swift': 'sourcecode.swift', '.c': 'sourcecode.c.c', '.m': 'sourcecode.c.objc', '.h': 'sourcecode.c.h', '.plist': 'text.plist.xml', '.xcassets': 'folder.assetcatalog', '.ttf': 'file', '.json': 'text.json'}
FRAMEWORKS = ['OpenGLES', 'AVFoundation', 'AudioToolbox', 'CoreAudio', 'Foundation', 'QuartzCore', 'GameController', 'CoreMedia', 'CoreVideo', 'WebKit']

objs = []
def add(key, isa, **kw):
    objs.append(f'\t\t{uid(key)} = {{isa = {isa}; ' + ' '.join(f'{k} = {v};' for k, v in kw.items()) + ' };')
    return uid(key)

# The icons of the wardrobe, for the version before: it packs the update and does not know the new ones
with open('App/Assets/icons.json', 'w') as f:
    json.dump(dict(re.findall(r'\.init\(\.icon, "(\w+)", "[^"]*", "([^"]+)"', open('App/Shell/Wardrobe.swift').read())), f, indent=1)
engine = ['Engine/' + f for f in files]
assets = ['App/Assets/Assets.xcassets', 'App/Assets/PixelType.ttf', 'App/Assets/awards.json', 'App/Assets/phone.json', 'App/Assets/hosts.json', 'App/Assets/walkers.json', 'App/Assets/duets.json', 'App/Assets/icons.json', 'App/Assets/moods.json']
paths = sorted(set(engine + swift + tests + other + assets))
for p in paths:
    add('ref ' + p, 'PBXFileReference', lastKnownFileType=q(TYPES[os.path.splitext(p)[1]]), name=q(os.path.basename(p)), path=q(p), sourceTree='SOURCE_ROOT')
lib = add('lib', 'PBXFileReference', explicitFileType='archive.ar', includeInIndex='0', path='libEngine.a', sourceTree='BUILT_PRODUCTS_DIR')
app = add('app', 'PBXFileReference', explicitFileType='wrapper.application', includeInIndex='0', path='Undertale.app', sourceTree='BUILT_PRODUCTS_DIR')
xct = add('xct', 'PBXFileReference', explicitFileType='wrapper.cfbundle', includeInIndex='0', path='UndertaleTests.xctest', sourceTree='BUILT_PRODUCTS_DIR')

bundled = add('bundled', 'PBXFileReference', lastKnownFileType='folder', path='Bundled', sourceTree='SOURCE_ROOT')
resources = add('resources', 'PBXResourcesBuildPhase', buildActionMask='2147483647', files=lst([add('bf bundled', 'PBXBuildFile', fileRef=bundled)] + [add('bf ' + a, 'PBXBuildFile', fileRef=uid('ref ' + a)) for a in assets]), runOnlyForDeploymentPostprocessing='0')

def sources(target, ps):
    return add('src ' + target, 'PBXSourcesBuildPhase', buildActionMask='2147483647', runOnlyForDeploymentPostprocessing='0',
               files=lst([add(f'bf {target} {p}', 'PBXBuildFile', fileRef=uid('ref ' + p)) for p in ps]))
fw = [add('bf fw lib', 'PBXBuildFile', fileRef=lib)]
fwrefs = []
for f in FRAMEWORKS:
    fwrefs.append(add('fw ' + f, 'PBXFileReference', lastKnownFileType='wrapper.framework', name=f + '.framework', path=f'System/Library/Frameworks/{f}.framework', sourceTree='SDKROOT'))
    fw.append(add('bf fw ' + f, 'PBXBuildFile', fileRef=uid('fw ' + f)))
frameworks = add('frameworks', 'PBXFrameworksBuildPhase', buildActionMask='2147483647', files=lst(fw), runOnlyForDeploymentPostprocessing='0')

def group(name, children): return add('group ' + name, 'PBXGroup', children=lst(children), name=q(name), sourceTree=q('<group>'))
def refs(prefix, ps): return [uid('ref ' + p) for p in ps if p.startswith(prefix)]
top = group('root', [bundled, 
    group('App', [group('Assets', refs('App/Assets', paths)), uid('ref App/Info.plist'), group('Shell', refs('App/Shell', paths)), group('Controls', refs('App/Controls/', [p for p in paths if '/Tests/' not in p])), group('Tests', refs('App/Controls/Tests', paths))]),
    group('Engine', [group('iOS bridge', refs('Engine/src/ios', paths)), group('Butterscotch', refs('Engine/src/', [p for p in paths if '/src/ios/' not in p])), group('Vendor', refs('Engine/vendor', paths))]),
    group('Frameworks', fwrefs),
    group('Products', [app, lib, xct])])

def configs(name, common, debug=None, release=None):
    ids = []
    for cfg, extra in (('Debug', debug or {}), ('Release', release or {})):
        s = {**common, **extra}
        body = '{' + ' '.join(f'{q(k)} = {lst([q(i) for i in v]) if isinstance(v, list) else q(v)};' for k, v in s.items()) + '}'
        ids.append(add(f'cfg {name} {cfg}', 'XCBuildConfiguration', name=cfg, buildSettings=body))
    return add('cfgs ' + name, 'XCConfigurationList', buildConfigurations=lst(ids), defaultConfigurationIsVisible='0', defaultConfigurationName='Release')

project_cfg = configs('project', {
    'SDKROOT': 'iphoneos', 'IPHONEOS_DEPLOYMENT_TARGET': '17.0', 'TARGETED_DEVICE_FAMILY': '1,2', 'SWIFT_VERSION': '5.0',
    'CLANG_ENABLE_MODULES': 'YES', 'CLANG_ENABLE_OBJC_ARC': 'YES', 'CODE_SIGN_STYLE': 'Automatic', 'DEVELOPMENT_TEAM': '',
    'MARKETING_VERSION': '0.1', 'CURRENT_PROJECT_VERSION': '1', 'ALWAYS_SEARCH_USER_PATHS': 'NO', 'PRODUCT_NAME': '$(TARGET_NAME)'},
    {'ONLY_ACTIVE_ARCH': 'YES', 'ENABLE_TESTABILITY': 'YES', 'SWIFT_OPTIMIZATION_LEVEL': '-Onone', 'SWIFT_ACTIVE_COMPILATION_CONDITIONS': 'DEBUG', 'DEBUG_INFORMATION_FORMAT': 'dwarf'},
    {'SWIFT_COMPILATION_MODE': 'wholemodule', 'VALIDATE_PRODUCT': 'YES', 'DEBUG_INFORMATION_FORMAT': 'dwarf-with-dsym'})
engine_cfg = configs('Engine', {
    'SKIP_INSTALL': 'YES', 'GCC_C_LANGUAGE_STANDARD': 'gnu17', 'USE_HEADERMAP': 'NO', 'CLANG_ENABLE_MODULES': 'NO',
    # -O2 in Debug too: an unoptimised interpreter is too slow to judge.
    'GCC_OPTIMIZATION_LEVEL': '2', 'GCC_WARN_INHIBIT_ALL_WARNINGS': 'YES', 'OTHER_CFLAGS': ['-ffp-contract=off'],
    'GCC_PREPROCESSOR_DEFINITIONS': defs + ['GLES_SILENCE_DEPRECATION'],
    'HEADER_SEARCH_PATHS': ['$(SRCROOT)/Engine/' + i for i in incs]})
app_cfg = configs('Undertale', {
    'PRODUCT_BUNDLE_IDENTIFIER': 'com.oliververnoum.undertaleport', 'INFOPLIST_FILE': 'App/Info.plist', 'ASSETCATALOG_COMPILER_APPICON_NAME': 'AppIcon', 'GENERATE_INFOPLIST_FILE': 'NO',
    'SWIFT_OBJC_BRIDGING_HEADER': 'App/Shell/Undertale-Bridging-Header.h', 'HEADER_SEARCH_PATHS': ['$(SRCROOT)/Engine/src/ios'],
    'GCC_PREPROCESSOR_DEFINITIONS': ['GLES_SILENCE_DEPRECATION'], 'LD_RUNPATH_SEARCH_PATHS': ['$(inherited)', '@executable_path/Frameworks']})
test_cfg = configs('UndertaleTests', {'PRODUCT_BUNDLE_IDENTIFIER': 'com.oliververnoum.undertaleport.tests', 'GENERATE_INFOPLIST_FILE': 'YES'})

PROJECT = uid('project')
dep_proxy = add('proxy', 'PBXContainerItemProxy', containerPortal=PROJECT, proxyType='1', remoteGlobalIDString=uid('target Engine'), remoteInfo='Engine')
dep = add('dep', 'PBXTargetDependency', target=uid('target Engine'), targetProxy=dep_proxy)
def target(name, kind, product, phases, cfg, deps=()):
    return add('target ' + name, 'PBXNativeTarget', name=name, productName=name, productType=q('com.apple.product-type.' + kind), productReference=product,
               buildPhases=lst(phases), buildRules='()', dependencies=lst(deps), buildConfigurationList=cfg)
targets = [target('Undertale', 'application', app, [sources('Undertale', swift), frameworks, resources], app_cfg, [dep]),
           target('Engine', 'library.static', lib, [sources('Engine', engine)], engine_cfg),
           target('UndertaleTests', 'bundle.unit-test', xct, [sources('UndertaleTests', tests)], test_cfg)]
add('project', 'PBXProject', attributes='{BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 1600; }', buildConfigurationList=project_cfg,
    compatibilityVersion=q('Xcode 14.0'), developmentRegion='en', hasScannedForEncodings='0', knownRegions='(en, Base, )', mainGroup=top,
    productRefGroup=uid('group Products'), projectDirPath='""', projectRoot='""', targets=lst(targets))

out = pathlib.Path('Undertale.xcodeproj'); out.mkdir(exist_ok=True)
(out / 'project.pbxproj').write_text('// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 56;\n\tobjects = {\n' + '\n'.join(objs) + f'\n\t}};\n\trootObject = {PROJECT};\n}}\n')
print(len(files), 'engine files,', len(swift), 'Swift files')
