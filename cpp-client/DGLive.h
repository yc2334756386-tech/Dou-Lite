#pragma once
#import "DGCommon.h"

extern NSNotificationName const DGLiveRoomsChanged;
extern NSNotificationName const DGLiveTestRequested;
NSArray<NSDictionary *> *DGCachedLiveRooms(void);
void DGReadLiveRooms(BOOL refresh,DGResult completion);
void DGRememberLiveRoom(NSDictionary *room);
NSDictionary *DGLiveRoomForAuthor(NSString *sec,NSString *uid);
UIViewController *DGMakeLiveRoom(NSDictionary *room);
