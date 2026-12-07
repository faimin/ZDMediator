# ZDMediator 独立容器

本目录记录 `feature/container` 分支引入的独立房间容器设计，方便框架维护者 review 实现、测试和迁移边界。

`ZDMContainer` 是一个可独立持有的服务作用域。每个房间会话可以创建一个容器，容器拥有自己的 `ZDMContext`、注册表、实例缓存、事件响应者、广播代理和失效状态。旧的 `ZDMOneForAll` 继续作为 App 默认容器的兼容入口，因此已有宏和类方法调用方可以逐步迁移。

本次改动解决的是房间服务共享 App 全局 mediator 导致的状态污染问题：房间 A 和房间 B 注册同一协议时，各自获得独立实例和 Context；A 失效后不会清空或影响 B。框架只提供容器能力，不依赖 UIKit，也不决定进房、切房、小窗或退房原因，这些策略仍由业务协调器负责。

## 快速示例

```objc
ZDMContext *context = [ZDMContext new];
context.extraObj = roomID;

ZDMContainer *container = [[ZDMContainer alloc] initWithContext:context];
[container registerService:@protocol(RoomService)
                   priority:0
             implementClass:RoomService.class
                    factory:^id(ZDMContainer *owner, ZDMContext *ownerContext) {
    return [[RoomService alloc] initWithContext:ownerContext];
}
          broadcastPriority:100];

id<RoomService> service = [container service:@protocol(RoomService) priority:0];
id<RoomEvent> events = [container broadcastProxyForProtocol:@protocol(RoomEvent)];
[events roomDidUpdate];

[container invalidateWithCompletion:^{
    // 容器内的清理钩子已经完成，再继续房间最终收尾。
}];
```

新容器默认绑定主队列，也可以通过 `initWithContext:queue:` 绑定调用方提供的串行队列。公开 API 和类型化广播都必须在该执行环境调用；服务对象自身的方法不会被框架自动切线程。

## 目录索引

- [设计说明](design.md)：为什么需要独立容器、API 和兼容策略。
- [架构与生命周期](architecture.md)：状态、队列、工厂、广播和失效清理的运行语义。
- [Review 清单](review-checklist.md)：建议逐项检查的实现和测试证据。

源码入口：`Sources/Classes/Public/ZDMContainer.h`。测试入口：`Example/Tests/Tests/ZDMContainer*Tests.*` 和 `ZDMLegacyCompatibilityTests.m`。
