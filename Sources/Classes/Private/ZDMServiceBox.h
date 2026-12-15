//
//  ZDMServiceBox.h
//  ZDMediator
//
//  Created by Zero.D.Saber on 2023/7/22.
//

#import <Foundation/Foundation.h>
#import "ZDMServiceContainer.h"

NS_ASSUME_NONNULL_BEGIN

@class ZDMServiceItem;

@interface ZDMServiceBox : NSObject

@property (nonatomic, unsafe_unretained) Class cls;
@property (nonatomic, copy) NSString *protocolName;
@property (nonatomic, assign) BOOL autoInit;
@property (nonatomic, assign) BOOL isAllClsMethod;
@property (nonatomic, assign) NSInteger priority;

/// 服务创建与广播元数据，与协议查找 priority 分开。
@property (nonatomic, copy, nullable) ZDMServiceFactory factory;
@property (nonatomic, assign) NSInteger broadcastPriority;
@property (nonatomic, assign) NSUInteger registrationOrder;

- (instancetype)initWithClass:(Class _Nullable)cls;

@end

/// 按广播优先级、注册顺序，取出注册表对应的已创建实例。
///
/// 服务可以自定义 isEqual:/hash，所以只按真实指针去重。
FOUNDATION_EXTERN NSArray *ZDMOrderedTargets(NSDictionary<NSString *, ZDMServiceBox *> *registerInfoDict,
                                             NSDictionary<NSString *, ZDMServiceItem *> *instanceDict);

NS_ASSUME_NONNULL_END
