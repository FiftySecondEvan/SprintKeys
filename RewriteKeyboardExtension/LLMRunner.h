// LLMRunner.h
// Exposes an Objective-C interface for local LLM inference to Swift via bridging header.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LLMRunner : NSObject

// Shared singleton accessor
+ (instancetype)sharedRunner;

// Configure the runner with a model path in the shared App Group container and desired thread count.
// Call this once before performing rewrites. If not called, the runner may still return a fallback result.
- (void)configureWithModelPath:(NSString *)modelPath threads:(NSInteger)threads;

// Asynchronously performs a rewrite with the specified mode ("Fix" or "Polish") and input text.
// Calls completion with the rewritten text or an error.
- (void)rewriteText:(NSString *)input
              mode:(NSString *)mode
         completion:(void (^)(NSString * _Nullable result, NSError * _Nullable error))completion;

// Language-aware variant used by the keyboard to improve quality
- (void)rewriteText:(NSString *)input
               mode:(NSString *)mode
           language:(NSString *)language
         completion:(void (^)(NSString * _Nullable result, NSError * _Nullable error))completion;

// Convenience method to support dynamic invocation with two arguments (request + completion)
- (void)rewriteWithRequest:(NSDictionary *)request
               completion:(void (^)(NSString * _Nullable result, NSError * _Nullable error))completion;

// Configure sampling parameters for local inference
- (void)setSamplingTemperature:(double)temperature;

// Preload the model into memory and prepare inference context. Calls completion on main queue.
- (void)preloadModelWithCompletion:(void (^)(BOOL success, NSError * _Nullable error))completion;

// Cancel the currently running rewrite request, if any. Completion handlers should be called with a cancellation error.
- (void)cancelCurrentRewrite;

@end

NS_ASSUME_NONNULL_END



