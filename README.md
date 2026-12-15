# ZDMediator

[![Platform](https://img.shields.io/badge/Platform-iOS_15%2B_|_macOS_10.13%2B_|_tvOS_12%2B_|_watchOS_5%2B_|_visionOS_1%2B-blue?style=flat&logo=apple&logoColor=white)](https://github.com/faimin/ZDMediator)
[![Version](https://img.shields.io/cocoapods/v/ZDMediator.svg?style=flat)](https://cocoapods.org/pods/ZDMediator)
[![License](https://img.shields.io/cocoapods/l/ZDMediator.svg?style=flat)](https://cocoapods.org/pods/ZDMediator)
[![CI](https://github.com/faimin/ZDMediator/actions/workflows/ci.yml/badge.svg)](https://github.com/faimin/ZDMediator/actions/workflows/ci.yml)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen.svg)](https://swift.org/package-manager)

模块通信中间件，用于模块间通信，支持自动注册、手动注册、强弱引用、实例方法、类方法调用。

## Example

To run the example project, clone the repo, and run `pod install` from the Example directory first.

参考用例：

- Objective-C: `Example/Tests/Tests`
- Swift: `Example/Tests/Tests/Test.swift`

## Requirements

- CocoaPods：iOS 15+、macOS 10.15+。
- Swift Package Manager（Swift tools 5.10+）：iOS 15+、macOS 10.13+、tvOS 12+、watchOS 5+、visionOS 1+。

## Installation

### CocoaPods

```ruby
pod 'ZDMediator'
```

### Swift Package Manager

在 Xcode 中：`File` → `Add Package Dependencies...`，输入仓库地址：

```
https://github.com/faimin/ZDMediator.git
```

或者在 `Package.swift` 中添加：

```swift
dependencies: [
    .package(url: "https://github.com/faimin/ZDMediator.git", from: "0.4.5")
]
```

### XCFramework

从 [GitHub Releases](https://github.com/faimin/ZDMediator/releases) 下载 `ZDMediator.xcframework.zip`，解压后将 `ZDMediator.xcframework` 拖入项目的 `Frameworks, Libraries, and Embedded Content` 中。

## Feature

- Mach-O 自动注册、运行时手动注册
- 支持 1 对 1、1 对多协议映射
- 支持实例方法和类方法服务
- 按需初始化与生命周期回调
- 事件注册、定向分发、全量广播
- 弱引用缓存与安全消息转发

## Usage

> 更多完整示例可查看 `Example/Tests/Tests` 和 `Example/Tests/Animals`。

### 1. 定义服务协议

推荐让业务协议继承 `ZDMCommonProtocol`，这样服务可以接入优先级、自定义创建、初始化回调和通用事件。

```objectivec
#import <ZDMediator/ZDMCommonProtocol.h>

@protocol AnimalProtocol <ZDMCommonProtocol>

- (NSString *)animalName;
- (void)eatFood;

@end
```

### 2. 自动注册

自动注册通过 Mach-O section 完成，通常直接写在实现文件顶部。

```objectivec
#import <ZDMediator/ZDMediator.h>

ZDMediator1V1Register(CatProtocol, ZDCat)
ZDMediatorOFARegister(AnimalProtocol, ZDCat, 0)
ZDMediatorOFARegister(AnimalProtocol, ZDDog, 10)

@implementation ZDDog

+ (NSInteger)zdm_priority {
    // 如果实现了该方法，会覆盖宏里传入的 priority
    return 12345;
}

@end
```

说明：

- `ZDMediator1V1Register(protocol, cls)` 等价于使用 `ZDMDefaultPriority` 的 1 对 1 注册。
- `ZDMediatorOFARegister(protocol, cls, priority)` 适合一个协议对应多个实现。
- 同一个协议下多个实现的 `priority` 不能重复。
- 如果类实现了 `+zdm_priority`，最终优先级以该方法返回值为准。

### 3. 手动注册

#### 注册实例

```objectivec
ZDCat *cat = [ZDCat new];
[ZDMOneForAll manualRegisterService:@protocol(CatProtocol) implementer:cat];
```

#### 注册指定优先级

```objectivec
ZDTiger *tiger = [ZDTiger new];
[ZDMOneForAll manualRegisterService:@protocol(AnimalProtocol)
                           priority:100
                        implementer:tiger
                          weakStore:NO];
```

#### 弱引用存储

适合不希望 mediator 强持有服务实例的场景。对象释放后，会自动从缓存中移除。

```objectivec
ZDTiger *tiger = [ZDTiger new];
[ZDMOneForAll manualRegisterService:@protocol(AnimalProtocol)
                           priority:100
                        implementer:tiger
                          weakStore:YES];
```

##### 注册覆盖与并发语义

- 服务身份由“协议 + 优先级”唯一确定；使用相同身份重新注册时，新实例会替换旧实例。
- 旧弱引用实例在新服务注册后释放时，不会移除新服务；强引用注册同样会替换旧弱引用服务的生命周期。
- 同一实例可以注册多个协议；实例释放后，各协议服务会独立清理。
- 手动注册支持并发调用。同一服务身份的并发注册会原子提交，最后完成内部注册提交的实例成为当前服务。

#### 注册类对象

如果 `implementer` 直接传入 `Class`，会按“类方法服务”处理。

```objectivec
[ZDMOneForAll manualRegisterService:@protocol(ZDClassProtocol)
                        implementer:ZDDog.class];

id<ZDClassProtocol> service = ZDMGetService(ZDClassProtocol);
NSArray *values = [service foo:@[@1, @2] bar:@[@3, @4, @5]];
```

### 4. 获取服务

#### 按协议读取

```objectivec
id<CatProtocol> cat = ZDMGetService(CatProtocol);
NSString *name = [cat name];
```

#### 按优先级读取

```objectivec
id<AnimalProtocol> dog = ZDMGetServiceWithPriority(AnimalProtocol, ZDDog.zdm_priority);
NSString *animalName = [dog animalName]; // 小狗
```

#### 只从缓存读取，不触发自动创建

```objectivec
id<AnimalProtocol> cachedAnimal = ZDMGetServiceFromCacheWithPriority(AnimalProtocol, 100);
```

#### 带类型校验地读取

```objectivec
ZDDog *dog = ZDMGetServiceWithClass(DogProtocol, ZDDog.zdm_priority, ZDDog);
```

说明：

- `ZDMGetService(proto)` 本质上使用 `ZDMDefaultPriority` 读取。
- 如果默认优先级没有注册，而该协议存在其它实现，内部会自动回退到当前最高优先级的实现。
- 只读缓存时可使用 `ZDMGetServiceFromCache(proto)` / `ZDMGetServiceFromCacheWithPriority(proto, priority)`。

### 5. 生命周期与上下文

`ZDMCommonProtocol` 里这些可选方法都已经在实现和测试中覆盖：

```objectivec
+ (NSInteger)zdm_priority;
+ (instancetype)zdm_createInstance:(ZDMContext *)context;
- (void)zdm_setup;
- (void)zdm_willDispose;
- (BOOL)zdm_handleEvent:(NSInteger)event
               userInfo:(id)userInfo
               callback:(ZDMCommonCallback)callback;
```

可以在初始化服务前先注入上下文：

```objectivec
ZDMOneForAll.shareInstance.context = [ZDMContext new];
ZDMOneForAll.shareInstance.context.launchOptions = launchOptions;
ZDMOneForAll.shareInstance.context.extraObj = extraObj;
```

说明：

- 实现 `+zdm_createInstance:` 时，服务会使用自定义工厂方法创建。
- 未实现时，默认走 `alloc/init`。
- 如果实现了 `-zdm_setup`，创建完成后会自动调用。
- 服务被替换、移除或释放前，如果实现了 `-zdm_willDispose`，会触发对应回调。

### 6. 移除服务

```objectivec
[ZDMOneForAll removeService:@protocol(CatProtocol)
                   priority:ZDMDefaultPriority
              autoInitAgain:NO];

XCTAssertNil(ZDMGetService(CatProtocol));
```

### 7. 事件注册与分发

#### 按事件 ID 注册响应者

```objectivec
[ZDMOneForAll registerResponder:@protocol(DogProtocol)
                       priority:100
                        eventId:@"100", @"200", nil];
```

```objectivec
[ZDMOneForAll dispatchWithEventId:@"100"
                       selAndArgs:@selector(zdm_handleEvent:userInfo:callback:),
                                   200,
                                   @{@"source": @"home"},
                                   ^id(NSString *name) {
    return name;
}];
```

#### 按 selector 注册响应者

```objectivec
[ZDMOneForAll registerResponder:@protocol(DogProtocol)
                       priority:100
                      selectors:@selector(foo:), @selector(bar:), nil];

NSArray *results = [ZDMOneForAll dispatchWithEventSelAndArgs:@selector(bar:),
                                                              @{@"name": @"zero.d.saber"}];
```

#### 按协议分发给所有实现

```objectivec
NSArray *names = [ZDMOneForAll dispatchWithProtocol:@protocol(AnimalProtocol)
                                         selAndArgs:@selector(animalName), nil];
```

#### 按 selector 广播给所有已注册服务

```objectivec
NSArray *results = [ZDMOneForAll dispatchWithSELAndArgs:@selector(application:didFinishLaunchingWithOptions:),
                                                            UIApplication.sharedApplication,
                                                            launchOptions];
```

说明：

- `dispatchWithProtocol:` 只会分发给指定协议的所有实现。
- `dispatchWithEventId:` / `dispatchWithEventSelAndArgs:` 只会分发给注册过该事件的服务。
- `dispatchWithSELAndArgs:` 会遍历所有已注册服务，只要能响应该 selector 就会执行。
- 返回值会收集所有非 `nil` 结果组成数组。
- 传入参数类型需要和 selector 声明严格对应，尤其是 `int` / `float` 这类基础类型不能混用。

### 8. 广播代理 `proxy`

`shareInstance.proxy` 是一个 `ZDMBroadcastProxy`，默认目标集合为所有已注册类。直接向它发消息即可广播。

```objectivec
ZDMBroadcastProxy<ZDMCommonProtocol> *proxy =
    (ZDMBroadcastProxy<ZDMCommonProtocol> *)ZDMOneForAll.shareInstance.proxy;

BOOL result = [proxy zdm_handleEvent:100
                            userInfo:@{@"a": @"aaaaa"}
                            callback:^id{
    return @(YES);
}];
```

如果需要缩小广播范围，也可以手动替换目标集合：

```objectivec
[ZDMOneForAll.shareInstance.proxy replaceTargetSet:@[ZDCat.class, ZDDog.class]];
```

说明：

- `proxy` 会把消息转发给所有能响应该 selector 的目标。
- 如果广播方法有返回值，最终返回值以最后一个响应者的结果为准。

### 9. Swift 用法

Swift 可以直接使用泛型化后的 `ZDMOneForAll<Protocol>`。

```swift
import ZDMediator

@objc protocol AProtocol {
    func foo(age: Int) -> String
}

final class APerson: NSObject, AProtocol {
    func foo(age: Int) -> String {
        "age = \(age)"
    }
}

let person = APerson()
ZDMOneForAll<AProtocol>.manualRegisterService(AProtocol.self, implementer: person)

let service = ZDMOneForAll<AProtocol>.service(AProtocol.self, priority: 0)
let value = service?.foo(age: 10)
```

## 结构

![architecture](./Resources/architecture.png)

## 粗略流程
![process](./Resources/process.png)

## Q&A

1. `priority`是做什么用的？

    查表`key`的一部分，是必须要设置的

2. 如何保证安全性的？

    执行方法调用的其实是`proxy`对象，内部通过消息转发把异常处理掉

## Swift Macho

> [一个实用的Swift属性](https://mp.weixin.qq.com/s/fEFL3GxYaRJ_f5n4UuwuiA)

```swift
@_used 
@_section("__DATA,__mod_init_func")
let initialize: @convention(c) () -> Void = {
    debugPrint("Swift Macho")
}
```

## Author

Zero.D.Saber, fuxianchao@gmail.com

## License

ZDMediator is available under the MIT license. See the LICENSE file for more info.

## 项目内独立容器

本项目的本地源码新增 `ZDMContainer`，旧 `ZDMOneForAll` 和宏继续访问 App 默认容器。新容器只支持主线程：注册、获取、类型化广播和失效都必须在主线程调用，其他线程访问在 Debug 下断言、Release 下被拒绝。服务方法不会自动切换线程；弱引用服务的释放清理和容器析构兜底清理会统一切回主队列。

```objc
// 独立容器只管理本会话注册，不加载 App 的 Mach-O 服务。
ZDMContainer *room = [[ZDMContainer alloc] initWithContext:context];
[room registerService:@protocol(RoomData) priority:0 implementClass:RoomDataService.class
              factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
    return [[RoomDataService alloc] initWithContext:context];
} broadcastPriority:1100];
id<RoomData> data = [room service:@protocol(RoomData) priority:0];
// 广播仅投递给已创建的实例，不会主动初始化其余注册。
id<RoomEvent> events = [room broadcastProxyForProtocol:@protocol(RoomEvent)];
[events receiveEvent];
[room invalidateWithCompletion:^{
    // 已执行清理钩子，此时再继续会话收尾；不要同步等待该回调。
}];
```

房间服务需要 App 级服务时，可以把 App 默认容器作为父级解析器。本地没有注册的服务会回退到父级，广播和失效仍只作用于本容器。父级只需实现 `ZDMServiceResolving`。

```objc
ZDMContainer *room = [[ZDMContainer alloc] initWithContext:context parent:ZDMOneForAll.defaultContainer];
id<AppConfig> config = [room service:@protocol(AppConfig) priority:0]; // 房间未注册时取 App 默认容器里的服务
```

广播或工厂内请求失效会立即拒绝新访问并停止后续投递，已进入的广播和工厂退出后再完成清理。重复请求不重复 dispose，各次完成回调各执行一次。完成不等于外部强持有对象已经物理释放。普通容器创建的服务代理和广播代理在所属容器失效后不再访问模块；协议声明内的空目标方法按完整签名返回零值。回退获得的服务代理属于父容器。

类型化广播允许跨协议投递，但目标的参数和返回类型必须与广播协议匹配。同名但签名不匹配的方法会被跳过。工厂并发创建、弱引用替换和代理失效的实现说明见[架构与生命周期](docs/container/architecture.md)。

Swift 接口为 `register(_:priority:implementation:factory:broadcastPriority:)`、`service(_:priority:)` 和 `invalidate(completion:)`。容器内相同类的多个协议共享实例，不同容器的实例独立。

`defaultContainer` 和工厂的 `owner` 参数使用 `ZDMServiceContainer`。已有显式类型的 Objective-C 调用可改用 `id<ZDMServiceContainer>`，Swift 可使用 `any ZDMServiceContainer`。房间工厂需要发起失效时，弱引用对应的 `ZDMContainer`，避免容器与工厂循环持有。

此目录来源与本地修改状态见 UPSTREAM.md；不代表上游已发布新版本。
