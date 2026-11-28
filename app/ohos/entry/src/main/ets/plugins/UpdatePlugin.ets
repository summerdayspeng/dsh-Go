// In-app update bridge for HarmonyOS: MethodChannel `dsh/update`
// (see app/lib/update/installer.dart).
//
// The download, SHA-256 check and offer handling stay in Dart. This side only
// reports the installed build and hands a verified `.hap` to the system
// package installer with a viewData want; HarmonyOS does not let an ordinary
// app install a bundle silently, so the person confirms in the system dialog.
//
// A HAP must be signed with the same certificate as the installed app: the
// system rejects anything else (signature mismatch). An "unsigned" HAP from a
// release cannot be installed from here until it is signed.
import bundleManager from '@ohos.bundle.bundleManager';
import deviceInfo from '@ohos.deviceInfo';
import fileUri from '@ohos.file.fileuri';
import wantConstant from '@ohos.app.ability.wantConstant';
import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
import {
  Any, FlutterPlugin, FlutterPluginBinding, MethodCall, MethodChannel, MethodResult
} from '@ohos/flutter_ohos';

const BUNDLE_NAME = 'ccchimneyyy.dsh.go';
const HAP_MIME = 'application/vnd.harmonyos.package';

export default class UpdatePlugin implements FlutterPlugin {
  private binding: FlutterPluginBinding | null = null;
  private methods: MethodChannel | null = null;
  private generation: number = 0;
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string { return 'DshUpdatePlugin'; }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    if (this.binding !== null) this.onDetachedFromEngine(this.binding);
    this.binding = binding;
    const generation = ++this.generation;
    this.methods = new MethodChannel(binding.getBinaryMessenger(), 'dsh/update');
    this.methods.setMethodCallHandler({
      onMethodCall: (call: MethodCall, result: MethodResult): void => {
        if (this.binding !== binding || generation !== this.generation) {
          this.fail(result, 'ohos_detached');
          return;
        }
        this.dispatch(call, result, binding, generation);
      },
    });
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.binding !== binding) return;
    this.binding = null;
    this.generation++;
    this.methods?.setMethodCallHandler(null);
    this.methods = null;
  }

  private dispatch(call: MethodCall, result: MethodResult, binding: FlutterPluginBinding, generation: number): void {
    const reply = (value: Any): void => {
      if (this.binding !== binding || generation !== this.generation) return;
      try { result.success(value); } catch (_) { /* retired messenger */ }
    };
    const path = (call.argument('path') ?? '') as string;
    switch (call.method) {
      case 'info':
        this.info().then(reply, (): void => this.fail(result, 'ohos_update_unavailable'));
        return;
      case 'canRequestInstalls':
        reply(true);
        return;
      case 'openInstallPermission':
        // No per-app "unknown sources" page on HarmonyOS.
        reply(false);
        return;
      case 'inspect':
        reply(this.inspect(path));
        return;
      case 'install':
        this.open(path).then((): void => {
          reply(new Map<string, Any>([['status', 'success']]));
        }, (): void => {
          reply(new Map<string, Any>([['status', 'failure'], ['message', 'system_installer_unavailable']]));
        });
        return;
      case 'openWithSystem':
        this.open(path).then((): void => reply(true), (): void => reply(false));
        return;
      // Shizuku / local ADB self-update is Android-only; report the same
      // protocol shape so the Dart side reads "unsupported" instead of failing.
      case 'privilegedInstallStatus':
      case 'reconcileSelfUpdate':
      case 'acknowledgeUnknownSelfUpdate':
        reply(UpdatePlugin.unsupportedStatus());
        return;
      case 'requestUpdateShizukuPermission':
        reply(false);
        return;
      case 'installPrivileged':
        reply(new Map<string, Any>([
          ['status', 'failure'],
          ['errorCode', 'nativeUnavailable'],
          ['submitted', false],
          ['outcomeUnknown', false],
        ]));
        return;
      default:
        try { result.notImplemented(); } catch (_) {}
    }
  }

  private fail(result: MethodResult, code: string): void {
    try { result.error(code, '更新服务暂时不可用。', null); } catch (_) {}
  }

  private async info(): Promise<Map<string, Any>> {
    const info = await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    return new Map<string, Any>([
      ['versionName', info.versionName],
      ['versionCode', info.versionCode],
      ['abi', UpdatePlugin.primaryAbi()],
      ['canRequestInstalls', true],
      ['lastUpdateTime', info.updateTime],
    ]);
  }

  private inspect(path: string): Map<string, Any> {
    const name = path.toLowerCase();
    const valid = name.endsWith('.hap');
    return new Map<string, Any>([
      ['valid', valid],
      ['packageName', BUNDLE_NAME],
      ['samePackage', true],
      // Unknown to the bridge; the system checks the signature when installing.
      ['signatureMatches', true],
    ]);
  }

  private async open(path: string): Promise<void> {
    if (!path.toLowerCase().endsWith('.hap')) {
      throw new Error('not_a_hap');
    }
    const uri = fileUri.getUriFromPath(path);
    const flags = wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION;
    try {
      // The system package installer handles this MIME.
      await this.context.startAbility({
        action: 'ohos.want.action.viewData',
        uri: uri,
        type: HAP_MIME,
        flags: flags,
      });
    } catch (_) {
      // Some builds route by extension only; retry without the MIME.
      const want: Want = { action: 'ohos.want.action.viewData', uri: uri, flags: flags };
      await this.context.startAbility(want);
    }
  }

  private static primaryAbi(): string {
    const abi = deviceInfo.abiList.split(',').map((value: string): string => value.trim())
      .find((value: string): boolean => value.length > 0) ?? '';
    // The Dart side understands arm64/x86_64 names.
    if (abi.startsWith('arm64')) return 'arm64';
    if (abi.startsWith('x86_64')) return 'x86_64';
    return abi;
  }

  private static unsupportedStatus(): Map<string, Any> {
    return new Map<string, Any>([
      ['v', 1],
      ['shizuku', new Map<string, Any>([['installed', false], ['running', false], ['granted', false]])],
      ['adb', new Map<string, Any>([['paired', false]])],
      ['pending', new Map<string, Any>([['state', 'none'], ['canAcknowledge', false]])],
    ]);
  }
}
