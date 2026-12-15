#import "ZDMServiceContainer.h"
#import "ZDMediatorDefine.h"
#import "ZDMBroadcastProxy+Private.h"

NS_ASSUME_NONNULL_BEGIN

// App 进程级容器，由旧外观持有并独立管理注册表、实例缓存和线程策略。
@interface ZDMDefaultContainer : NSObject <ZDMServiceContainer, ZDMBroadcastProviding>

- (instancetype)initForApp;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, strong, nullable) ZDMContext *context;
@property (nonatomic, strong) ZDMBroadcastProxy *proxy;

#pragma mark - Set

/// register implementer Class to map
///
/// - Parameters:
///   - serviceProtocol: protocol
///   - priority: priority of service
///   - cls: implementer Class (instance or Class)
- (void)registerService:(Protocol *)serviceProtocol
               priority:(NSInteger)priority
         implementClass:(Class)cls;

/// register implementer to map manually
///
/// - Parameters:
///   - serviceProtocol: protocol
///   - priority: priority of service
///   - obj: protocol implementer (instance or Class),
///   if obj is a class, the `isAllClsMethod` will be set `true`
///   - weakStore: strong ref or weak ref, default is NO (strong ref)
- (void)manualRegisterService:(Protocol *)serviceProtocol
                     priority:(NSInteger)priority
                  implementer:(id)obj
                    weakStore:(BOOL)weakStore;

/// register implementer to map manually with default priority and strong store
///
/// - Parameters:
///   - serviceProtocol: protocol
///   - obj: protocol implementer (instance or Class),
///   if obj is a class, the `isAllClsMethod` will be set `true`
- (void)manualRegisterService:(Protocol *)serviceProtocol
                  implementer:(id)obj;

#pragma mark - Get

/// get service instance with protocol, auto create if need
///
/// - Parameters:
///   - serviceProtocol: protocol of service
///   - priority: priority
- (id _Nullable)service:(Protocol *)serviceProtocol priority:(NSInteger)priority;

/// get service instance with protocol name, auto create if need
///
/// - Parameters:
///   - serviceName: protocol of service
///   - priority: priority
- (id _Nullable)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority;

/// get service instance with protocol name, don't auto create if `onlyFromCache` is `true`.
///
/// - Parameters:
///   - serviceName: protocol of service
///   - priority: priority
///   - onlyFromCache:
- (id _Nullable)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache;

/// delete service from store map
///
/// - Parameters:
///   - serviceProtocol protocol of service
///   - autoInitAgain whether init again
/// - Returns: whether removed success
- (BOOL)removeService:(Protocol *)serviceProtocol
             priority:(NSInteger)priority
        autoInitAgain:(BOOL)autoInitAgain;

#pragma mark - Event

/// register event to service module, match with `+dispatchWithEventId:selAndArgs:`
///
/// - Parameters:
///   - serviceProtocol: protocol of service
///   - priority: responder priority, != service priority
///   - eventId: multi event
- (void)registerResponder:(Protocol *)serviceProtocol
                 priority:(NSInteger)priority
                  eventId:(NSString *)eventId
                arguments:(va_list)arguments;

/// register SEL event to service module, match with `+dispatchWithEventSelAndArgs:`
///
/// - Parameters:
///   - serviceProtocol: protocol of service
///   - priority: reponder priority, != service priority
///   - selector: multi SEL event, end with nil
- (void)registerResponder:(Protocol *)serviceProtocol
                 priority:(NSInteger)priority
                selectors:(SEL)selector
                arguments:(va_list)arguments;

#pragma mark - Dispatch

/// dispatch event with serviceName
///
/// 参数类型必须与SEL中的参数类选一一对应。
///
/// float 与 int 不能混用，浮点数需要加小数点，type也一样。
/// 如果sel的第一个参数为整数，那么param传nil为跳过，其它参数正常传。
///
/// - Parameters:
///   - protocol: service
///   - selector: SEL and multi any type paramters, end with nil
/// - Returns: values of methods result
- (NSArray<id> *)dispatchWithProtocol:(Protocol *)protocol
                             selector:(SEL)selector
                            arguments:(va_list)arguments;

/// dispatch event with eventId, match with `+registerResponder:priority:eventId:`
///
/// 参数类型必须与SEL中的参数类选一一对应。
///
/// float 与 int 不能混用，浮点数需要加小数点，type也一样。
/// 如果sel的第一个参数为整数，那么param传nil为跳过，其它参数正常传。
///
/// - Parameters:
///   - eventId: event id
///   - selector: SEL and multi any type paramters, end with nil
/// - Returns: values of methods result
- (NSArray<id> *)dispatchWithEventId:(NSString *)eventId
                            selector:(SEL)selector
                           arguments:(va_list)arguments;

/// dispatch event with SEL as eventId, match with `+registerResponder:priority:selectors:`
///
/// 参数类型必须与SEL中的参数类选一一对应。
///
/// float 与 int 不能混用，浮点数需要加小数点，type也一样。
/// 如果sel的第一个参数为整数，那么param传nil为跳过，其它参数正常传。
///
/// - Parameters:
///   - selector: SEL and multi any type paramters
/// - Returns: values of methods result
- (NSArray<id> *)dispatchWithEventSelector:(SEL)selector arguments:(va_list)arguments;

/// dispatch SEL to registered services if it implement the SEL
///
/// 参数类型必须与SEL中的参数类选一一对应。
///
/// float 与 int 不能混用，浮点数需要加小数点，type也一样。
/// 如果sel的第一个参数为整数，那么param传nil为跳过，其它参数正常传。
///
/// - Parameters:
///   - selector: SEL and multi any type paramters
/// - Returns: return values of methods
- (NSArray<id> *)dispatchWithSelector:(SEL)selector arguments:(va_list)arguments;

/// get all initialized objects in mediator
/// store in weakTable
- (NSHashTable *)allInitializedObjects;

/// get all register classes in mediator
- (NSOrderedSet<Class> *)allRegisterClasses;

@end

NS_ASSUME_NONNULL_END
