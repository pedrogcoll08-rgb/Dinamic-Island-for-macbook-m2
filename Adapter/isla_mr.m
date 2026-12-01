// Puente a MediaRemote (Reproduciendo ahora). Se carga DENTRO de /usr/bin/perl, que es un binario de Apple con permiso para usar MediaRemote
// (desde macOS 15.4 las apps normales reciben datos vacíos). Mismo principio que «mediaremote-adapter». Código propio.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

typedef void (^MRInfoBlock)(CFDictionaryRef);
typedef void (^MRBoolBlock)(Boolean);
typedef void (*FnGetInfo)(dispatch_queue_t, MRInfoBlock);
typedef void (*FnGetPlaying)(dispatch_queue_t, MRBoolBlock);
typedef void (*FnRegister)(dispatch_queue_t);
typedef Boolean (*FnSend)(int, CFDictionaryRef);
typedef void (*FnSetElapsed)(double);

static void *H;
static FnGetInfo getInfo; static FnGetPlaying getPlaying; static FnRegister reg; static FnSend sendCmd; static FnSetElapsed setElapsed;

static int cargar(void) {
    if (H) return 1;
    H = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!H) return 0;
    getInfo = dlsym(H, "MRMediaRemoteGetNowPlayingInfo");
    getPlaying = dlsym(H, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    reg = dlsym(H, "MRMediaRemoteRegisterForNowPlayingNotifications");
    sendCmd = dlsym(H, "MRMediaRemoteSendCommand");
    setElapsed = dlsym(H, "MRMediaRemoteSetElapsedTime");
    return getInfo && getPlaying && reg && sendCmd;
}

static NSData *lastArt;
static id val(NSDictionary *d, NSString *k) { id v = d[k]; return (v && v != [NSNull null]) ? v : nil; }

static void emitir(void) {
    dispatch_queue_t q = dispatch_get_main_queue();
    getInfo(q, ^(CFDictionaryRef cf) {
        NSDictionary *d = (__bridge NSDictionary *)cf ?: @{};
        getPlaying(q, ^(Boolean playing) {
            NSMutableDictionary *o = [NSMutableDictionary dictionary];
            o[@"playing"] = @(playing);
            NSString *t = val(d, @"kMRMediaRemoteNowPlayingInfoTitle");
            if (t) o[@"title"] = t;
            NSString *a = val(d, @"kMRMediaRemoteNowPlayingInfoArtist"); if (a) o[@"artist"] = a;
            NSString *al = val(d, @"kMRMediaRemoteNowPlayingInfoAlbum"); if (al) o[@"album"] = al;
            NSNumber *du = val(d, @"kMRMediaRemoteNowPlayingInfoDuration"); if (du) o[@"duration"] = du;
            NSNumber *el = val(d, @"kMRMediaRemoteNowPlayingInfoElapsedTime"); if (el) o[@"elapsed"] = el;
            NSNumber *rt = val(d, @"kMRMediaRemoteNowPlayingInfoPlaybackRate"); if (rt) o[@"rate"] = rt;
            NSDate *ts = val(d, @"kMRMediaRemoteNowPlayingInfoTimestamp"); if (ts) o[@"ts"] = @(ts.timeIntervalSince1970);
            NSData *art = val(d, @"kMRMediaRemoteNowPlayingInfoArtworkData");
            if (art.length) { if (![art isEqualToData:lastArt]) { lastArt = [art copy]; o[@"art"] = [art base64EncodedStringWithOptions:0]; } }
            // sin carátula en este aviso: se conserva la anterior y NO se avisa (Chrome la quita y la pone cada segundo)
            NSData *js = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
            if (js) { fwrite(js.bytes, 1, js.length, stdout); fputc('\n', stdout); fflush(stdout); }
        });
    });
}

// Escribe una línea JSON cada vez que cambia lo que suena. No vuelve hasta que muere el proceso.
void isla_stream(void) {
    @autoreleasepool {
        if (!cargar()) { printf("{\"error\":\"no se pudo cargar MediaRemote\"}\n"); fflush(stdout); return; }
        dispatch_queue_t q = dispatch_get_main_queue();
        reg(q);
        NSArray *nombres = @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"];
        for (NSString *n in nombres)
            [[NSNotificationCenter defaultCenter] addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *x) { emitir(); }];
        emitir();
        // sondeo suave por si alguna notificación no llega (algunas apps solo publican la posición)
        [NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(NSTimer *t) { emitir(); }];
        [[NSRunLoop mainRunLoop] run];
    }
}

// Orden puntual: variable de entorno ISLA_CMD (número de comando de MediaRemote) y, para buscar, ISLA_SEEK (segundos).
void isla_cmd(void) {
    @autoreleasepool {
        if (!cargar()) return;
        const char *c = getenv("ISLA_CMD"), *s = getenv("ISLA_SEEK");
        if (s && setElapsed) setElapsed(atof(s));
        else if (c) sendCmd(atoi(c), NULL);
        usleep(150000);
    }
}
