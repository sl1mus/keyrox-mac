#ifndef KEYROX_SERVICE_H
#define KEYROX_SERVICE_H
#ifdef __cplusplus
extern "C" {
#endif
/* User-session LaunchAgent only. 0 means the requested registration was verified. */
int keyrox_service_install(const char *source);
int keyrox_service_uninstall(void);
int keyrox_service_cli_install(void);
#ifdef __cplusplus
}
#endif
#ifdef __OBJC__
#import <Foundation/Foundation.h>
NSDictionary *keyrox_service_status(void);
#endif
#endif
