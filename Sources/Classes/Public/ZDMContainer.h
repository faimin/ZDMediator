#import <Foundation/Foundation.h>
#import "ZDMContext.h"

NS_ASSUME_NONNULL_BEGIN
@class ZDMContainer;

/// 工厂使用所属容器的上下文，避免房间服务访问 App 全局 Context。
typedef id _Nullable (^ZDMServiceFactory)(ZDMContainer *container, ZDMContext * _Nullable context);

/// 独立服务作用域；公开操作由调用方在绑定的串行队列执行。
@interface ZDMContainer : NSObject
- (instancetype)initWithContext:(ZDMContext * _Nullable)context;
- (instancetype)initWithContext:(ZDMContext * _Nullable)context queue:(dispatch_queue_t)queue;
/// 创建带父容器的子容器，使用主队列。
- (instancetype)initWithContext:(ZDMContext * _Nullable)context parent:(ZDMContainer * _Nullable)parent;
/// 子容器本地找不到服务时，按“协议 + priority”回退到父容器解析。
///
/// - 本地注册会遮蔽父容器中同协议的服务；回退只用于本地没有该协议（或指定 priority）的注册。
/// - 回退得到的服务由父容器创建、缓存和清理，子容器失效不会影响它们。
/// - 广播、`removeService:` 和失效都只作用于本容器，不会穿透到父容器。
/// - 子容器强持有父容器，父容器不持有子容器；父容器不能在创建之后更换。
/// - 回退时会在当前线程访问父容器，所以父容器必须与子容器绑定同一个串行队列（App 默认容器除外）。
- (instancetype)initWithContext:(ZDMContext * _Nullable)context parent:(ZDMContainer * _Nullable)parent queue:(dispatch_queue_t)queue NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, strong, readonly, nullable) ZDMContext *context;
/// 本地解析失败时回退使用的父容器。
@property (nonatomic, strong, readonly, nullable) ZDMContainer *parent;
@property (nonatomic, assign, readonly, getter=isInvalidated) BOOL invalidated;

/// 服务优先级用于查找，广播优先级独立控制执行顺序。
- (void)registerService:(Protocol *)protocol priority:(NSInteger)priority implementClass:(Class)cls factory:(ZDMServiceFactory _Nullable)factory broadcastPriority:(NSInteger)broadcastPriority NS_SWIFT_NAME(register(_:priority:implementation:factory:broadcastPriority:));
- (void)manualRegisterService:(Protocol *)protocol priority:(NSInteger)priority implementer:(id)object weakStore:(BOOL)weakStore;
- (id _Nullable)service:(Protocol *)protocol priority:(NSInteger)priority;
- (id _Nullable)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache;
- (BOOL)removeService:(Protocol *)protocol priority:(NSInteger)priority;

/// 类型化代理只广播给已创建实例，空目标仍保留协议方法签名。
- (id)broadcastProxyForProtocol:(Protocol *)protocol;
/// 立即拒绝新访问；完成回调可能在当前活动广播/工厂退出后执行。
- (void)invalidate;
- (void)invalidateWithCompletion:(dispatch_block_t _Nullable)completion NS_SWIFT_NAME(invalidate(completion:));
@end
NS_ASSUME_NONNULL_END
