#pragma once
#import <Foundation/Foundation.h>

// These caches retain original compressed media across app launches.
NSURL *DGRecentVideo(NSString *source);
void DGRememberVideo(NSString *source, NSURL *existingFile);
NSData *DGReadImageBytes(NSString *source);
void DGRememberImageBytes(NSString *source, NSData *data);
