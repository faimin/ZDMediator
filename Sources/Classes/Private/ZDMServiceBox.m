//
//  ZDMServiceBox.m
//  ZDMediator
//
//  Created by Zero.D.Saber on 2023/7/22.
//

#import "ZDMServiceBox.h"
#import "ZDMServiceItem.h"

@implementation ZDMServiceBox

- (void)dealloc {
    NSLog(@"%s", __PRETTY_FUNCTION__);
}

- (instancetype)initWithClass:(Class)cls {
    if (self = [self init]) {
        _cls = cls;
    }
    return self;
}

@end

NSArray *ZDMOrderedTargets(NSDictionary<NSString *, ZDMServiceBox *> *registerInfoDict,
                           NSDictionary<NSString *, ZDMServiceItem *> *instanceDict) {
    NSArray *boxes = [registerInfoDict.allValues sortedArrayUsingComparator:^NSComparisonResult(ZDMServiceBox *a, ZDMServiceBox *b) {
        if (a.broadcastPriority != b.broadcastPriority) {
            return a.broadcastPriority > b.broadcastPriority ? NSOrderedAscending : NSOrderedDescending;
        }
        if (a.registrationOrder == b.registrationOrder) {
            return NSOrderedSame;
        }
        return a.registrationOrder < b.registrationOrder ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSMutableArray *targets = [NSMutableArray new];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    for (ZDMServiceBox *box in boxes) {
        id value = instanceDict[NSStringFromClass(box.cls)].obj;
        if (value && ![seen containsObject:value]) {
            [seen addObject:value];
            [targets addObject:value];
        }
    }
    return targets;
}
