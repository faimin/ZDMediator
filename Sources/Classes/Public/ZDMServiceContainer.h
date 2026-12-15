#import "ZDMServiceResolving.h"
#import "ZDMContext.h"

NS_ASSUME_NONNULL_BEGIN

@protocol ZDMServiceContainer;

/// 工厂使用实际创建服务的容器及其上下文。需要操作房间生命周期时，可弱引用具体房间容器。
typedef id _Nullable (^ZDMServiceFactory)(id<ZDMServiceContainer> container, ZDMContext * _Nullable context);

/// App 默认容器与独立容器共享的服务管理接口。
@protocol ZDMServiceContainer <ZDMServiceResolving>

@property (nonatomic, strong, readonly, nullable) ZDMContext *context;

/// 服务优先级用于查找，广播优先级独立控制执行顺序。
- (void)registerService:(Protocol *)protocol
               priority:(NSInteger)priority
         implementClass:(Class)cls
                factory:(ZDMServiceFactory _Nullable)factory
      broadcastPriority:(NSInteger)broadcastPriority NS_SWIFT_NAME(register(_:priority:implementation:factory:broadcastPriority:));

- (void)manualRegisterService:(Protocol *)protocol
                     priority:(NSInteger)priority
                  implementer:(id)object
                    weakStore:(BOOL)weakStore;

- (BOOL)removeService:(Protocol *)protocol priority:(NSInteger)priority;

/// 类型化代理只广播给已创建实例，空目标仍保留协议方法签名。
- (id)broadcastProxyForProtocol:(Protocol *)protocol;

@end

NS_ASSUME_NONNULL_END
