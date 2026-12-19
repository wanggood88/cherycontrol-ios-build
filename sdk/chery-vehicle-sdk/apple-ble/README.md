# CheryBLEKeySDK（实验性）

独立的 Swift 蓝牙钥匙协议组件，支持 iOS、watchOS 与 macOS。它不依赖云端 `CheryVehicleSDK`。构造对象不会联网、扫描或连接；显式调用 `IngeekProvisioningClient` 才执行钥匙服务请求，显式调用蓝牙适配器才连接车辆，不发送车控指令。

Swift Package Manager 选择产品 `CheryBLEKeySDK`，代码中使用：

```swift
import CheryBLEKeySDK

// 只构建协议查询。由调用者决定是否通过自己的 BLE 连接发送返回的帧。
var query = try IngeekInformationQuery(serial: 1, maximumWriteLength: 20)
let packets = query.requestPackets
```

主要接口：

| 用途 | 接口 |
|---|---|
| 帧、分包和有界重组 | `IngeekBLEFrame`、`IngeekBLERequestFragmenter`、`IngeekBLEResponseAssembler` |
| 协议信息与能力解析 | `IngeekInformationQuery`、`IngeekVehicleHello`、`IngeekAttributeConfiguration` |
| 本机身份和公钥 | `IngeekTargetDeviceIdentity`、`IngeekTargetIdentityKeychain`、`IngeekTargetPublicIdentity` |
| 已授权材料解析及本地校验 | `IngeekDownloadedKeyMaterial`、`IngeekWrappedKeyEnvelope`、`IngeekAuthorizedKeyImport` |
| 应用范围加密材料存储 | `IngeekAuthorizedKeyStore(namespace:)`；不会替换已有不同材料 |
| 经典握手状态机 | `IngeekClassicHandshake`、`IngeekClassicHandshakeBackend`、`IngeekClassicSessionBackend` |
| 会话派生、加密与 MAC | `IngeekSessionDerivation`、`IngeekSessionCipher`、`IngeekSessionMAC` |
| 云端初始化、状态与材料领取 | `IngeekProvisioningClient`、`IngeekProvisioningCredentials`、`IngeekProvisioningConfiguration` |
| 认证后报文构建 | `IngeekPostAuthenticationPayload` |
| Android 对应实现的离线请求草稿 | `IngeekSharedKeyLoadDraft`、`IngeekRequestParameterCipher` |

`IngeekAuthorizedKeyStore` 的初始化是可抛错操作。默认 Keychain 服务名是 `io.github.cheryvehiclesdk.ble.authorized.v1`；应用也可传入自己的 namespace。库不读取其他 App 的 Keychain，也不自动迁移旧实验 App 的材料。

所有握手和查询均由调用者驱动。断开时取消/重置握手，使用串行执行上下文；传输写入成功不代表钥匙认证成功。`sessionVerified` 只表示实现的密码学阶段通过，不代表车辆已允许解锁、点火或被动进入。

当前包含协议帧、材料校验和经典会话组件，已提供前台 CoreBluetooth 适配器 `BLEKeySessionController`；调用者仍需提供合法签发给本机的授权材料、明确的系统配对交互及实车验证。新增初始化00、查询35和下载31的账号授权流程；首次车辆授权仍须由官方流程完成，不提供未知注册32、授权增删、持续后台测距或已验证的无感解锁闭环。Android 兼容标志和配置预设属于显式候选，不能证明 iOS/watchOS 的服务器或车端支持。

测试使用可公开的合成数据和一次性 RSA 测试私钥，不包含真实账号、车辆授权材料、用户私钥或原始用户蓝牙报文。

```sh
swift test --filter Ingeek
```

可通过仓库根包的 `CheryBLEKeySDK` 产品集成，也可将本目录作为独立 Swift Package：`swift test --package-path apple-ble`。独立实验 App 与首轮测试说明见 [BLEKeyLab](../examples/BLEKeyLab/README.md) 和 [实现分析](../docs/bluetooth-key.md)。

## 账号到本机材料

`IngeekProvisioningClient` 独立接收账号手机号、`dtspUserId` 和当前 TSP `sdk_token`，不接收账号密码。示例 App 使用云端 `CheryVehicleSDK` 登录及读取车辆后再传入。请求参数保护所需的固定互操作配置在示例 `ProvisioningProtocolConstants.swift` 中；它们不是个人 token、车辆根钥匙或私钥。

显式依次调用 `initialize(for:credentials:)`、`keyStatus(vin:)`、`downloadAndSave(vin:identity:store:)`；需要注入会话安全保存回调，在请求开始和 SDK Authorization 轮换时保存当前绑定上下文。不要自动重试初始化或下载，也不要把其他账号、目标或配置的授权传入当前会话。

领取仅接受同一 VIN 的新鲜状态1/2；本地已存在材料时不发送领取请求。原手机钥匙是否受影响仍未验证；调用前应向操作者明确说明并取得操作意图。后续蓝牙认证仍为独立步骤。

## 0.1.2 实验模块 / 仓库 v0.15.1

新增 `IngeekBLETarget`（原始ID与派生广播名校验）、`IngeekPairingState`（配对显示状态）、`IngeekVendorPairingObserver`（原厂DigitalKit的配对码及连接事件观察）。前两项无网络和蓝牙副作用，观察器不初始化、连接、登记或领取钥匙。原厂 SDK 由调用方提供，独立协议组件和 Watch 的车端认证不能沿用原厂 iPhone 成功结论。详见[完整接入与边界](../docs/ble-vendor-pairing.md)。
