// LLMRunner.mm
// Objective-C++ implementation (scaffold) for bridging llama.cpp to Swift

#import "LLMRunner.h"
#import <UIKit/UIKit.h>
#if __has_include("llama.h")
#import "llama.h"
#define LLAMA_BRIDGE_AVAILABLE 1
#else
#define LLAMA_BRIDGE_AVAILABLE 0
#endif

@implementation LLMRunner
{
    NSString *_modelPath;
    NSInteger _threads;
    double _temperature;
    // Simulated model handle and state
    BOOL _modelLoaded;
    BOOL _isGenerating;
    dispatch_queue_t _workQueue;
    NSOperationQueue *_opQueue;
#if LLAMA_BRIDGE_AVAILABLE
    llama_model *_llamaModel;
    llama_context *_llamaCtx;
#endif
}

+ (instancetype)sharedRunner {
    static LLMRunner *runner;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        runner = [[LLMRunner alloc] init];
        runner->_workQueue = dispatch_queue_create("com.ev.sprintkeys.llmrunner", DISPATCH_QUEUE_SERIAL);
        runner->_opQueue = [[NSOperationQueue alloc] init];
        runner->_opQueue.maxConcurrentOperationCount = 1;
#if LLAMA_BRIDGE_AVAILABLE
        runner->_llamaModel = NULL;
        runner->_llamaCtx = NULL;
#endif
        runner->_temperature = 0.2;
    });
    return runner;
}

- (void)configureWithModelPath:(NSString *)modelPath threads:(NSInteger)threads {
    _modelPath = [modelPath copy];
    _threads = MAX(1, threads);
#if LLAMA_BRIDGE_AVAILABLE
    if (_llamaCtx) { llama_free(_llamaCtx); _llamaCtx = NULL; }
    if (_llamaModel) { llama_free_model(_llamaModel); _llamaModel = NULL; }
#endif
    _modelLoaded = NO;
}

- (void)setSamplingTemperature:(double)temperature {
    _temperature = MAX(0.0, MIN(2.0, temperature));
}

- (void)rewriteWithRequest:(NSDictionary *)request
               completion:(void (^)(NSString * _Nullable result, NSError * _Nullable error))completion {
    NSString *input = request[@"input"] ?: @"";
    NSString *mode = request[@"mode"] ?: @"Fix";
    NSString *lang = request[@"lang"] ?: @"en_US";
    NSNumber *tempNum = request[@"temp"]; if (tempNum != nil) { [self setSamplingTemperature:tempNum.doubleValue]; }
    [self rewriteText:input mode:mode language:lang completion:completion];
}

- (void)preloadModelWithCompletion:(void (^)(BOOL success, NSError * _Nullable error))completion {
    {
        dispatch_async(_workQueue, ^{
#if LLAMA_BRIDGE_AVAILABLE
            static dispatch_once_t onceToken;
            dispatch_once(&onceToken, ^{ llama_backend_init(); });

            // If already loaded, succeed immediately
            if (_llamaCtx != NULL && _llamaModel != NULL) {
                _modelLoaded = YES;
                if (completion) {
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
                }
                return;
            }

            if (_modelPath.length == 0) {
                if (completion) {
                    NSError *err = [NSError errorWithDomain:@"LLMRunner" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"Model path is empty"}];
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
                }
                return;
            }

            struct llama_model_params mparams = llama_model_default_params();
            // mmap helps with large models on device
            mparams.use_mmap = true;
            _llamaModel = llama_load_model_from_file([_modelPath UTF8String], mparams);
            if (_llamaModel == NULL) {
                if (completion) {
                    NSError *err = [NSError errorWithDomain:@"LLMRunner" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"Failed to load GGUF model"}];
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
                }
                return;
            }

            struct llama_context_params cparams = llama_context_default_params();
            cparams.n_ctx    = 2048;
            cparams.n_threads = (int)MAX(1, _threads);
            _llamaCtx = llama_new_context_with_model(_llamaModel, cparams);
            if (_llamaCtx == NULL) {
                llama_free_model(_llamaModel); _llamaModel = NULL;
                if (completion) {
                    NSError *err = [NSError errorWithDomain:@"LLMRunner" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"Failed to create llama context"}];
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
                }
                return;
            }

            _modelLoaded = YES;
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
            }
#else
            // Simulate model loading latency
            [NSThread sleepForTimeInterval:1.0];
            _modelLoaded = YES;
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
            }
#endif
        });
    }
}

- (void)rewriteText:(NSString *)input
              mode:(NSString *)mode
         completion:(void (^)(NSString * _Nullable result, NSError * _Nullable error))completion {
    [self rewriteText:input mode:mode language:@"en_US" completion:completion];
    return;
}

- (void)rewriteText:(NSString *)input
               mode:(NSString *)mode
           language:(NSString *)language
         completion:(void (^)(NSString * _Nullable result, NSError * _Nullable error))completion {
    if (!_modelLoaded) {
        [self preloadModelWithCompletion:^(BOOL success, NSError * _Nullable error) {
            if (success) {
                [self rewriteText:input mode:mode language:language completion:completion];
            } else {
                if (completion) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        completion(nil, error);
                    });
                }
            }
        }];
        return;
    }

    NSBlockOperation *op = [NSBlockOperation blockOperationWithBlock:^{
        _isGenerating = YES;

        if ([op isCancelled]) {
            _isGenerating = NO;
            if (completion) {
                NSError *cancelErr = [NSError errorWithDomain:@"LLMRunner" code:-999 userInfo:@{NSLocalizedDescriptionKey: @"Generation cancelled"}];
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(nil, cancelErr);
                });
            }
            return;
        }
#if LLAMA_BRIDGE_AVAILABLE
        if (_llamaCtx != NULL && _llamaModel != NULL) {
            // Build a compact instruction + input prompt for grammar-aware rewrite
            NSString *inst;
            if ([[mode lowercaseString] isEqualToString:@"fix"]) {
                inst = @"You are a writing assistant. Correct spelling and grammar while preserving the original meaning and tone. Make minimal changes. Output only the corrected text.";
            } else {
                inst = @"You are a writing assistant. Improve clarity, grammar, and flow while preserving the original meaning. Lightly rephrase to sound natural and concise. Output only the revised text.";
            }
            NSString *promptStr = [NSString stringWithFormat:@"%@\n\nText:\n%@", inst, input ?: @""];

            // Tokenize prompt
            std::string sprompt([promptStr UTF8String]);
            std::vector<llama_token> prompt_tokens = llama_tokenize(_llamaModel, sprompt, true, true);
            if (prompt_tokens.empty()) {
                prompt_tokens.push_back(llama_token_bos(_llamaModel));
            }

            // Evaluate the prompt
            if (llama_eval(_llamaCtx, prompt_tokens.data(), (int)prompt_tokens.size(), 0, (int)MAX(1, _threads)) != 0) {
                // Fall through to heuristic on failure
            } else {
                std::string out;
                const int n_vocab = llama_n_vocab(_llamaModel);
                const int max_new_tokens = 96;
                std::vector<llama_token> last_tokens;
                last_tokens.reserve(256);

                for (int i = 0; i < max_new_tokens; ++i) {
                    if ([op isCancelled]) { break; }
                    const float * logits = llama_get_logits(_llamaCtx);
                    if (logits == nullptr) { break; }

                    std::vector<llama_token_data> candidates;
                    candidates.reserve(n_vocab);
                    for (int token_id = 0; token_id < n_vocab; ++token_id) {
                        candidates.push_back({ token_id, logits[token_id], 0.0f });
                    }
                    llama_token_data_array cur = { candidates.data(), (size_t)candidates.size(), false };

                    // Basic sampling: top-p then temperature
                    const int   top_k = 40;
                    const float top_p = 0.95f;
                    const float temp  = (float)MAX(0.0, MIN(2.0, _temperature));

                    llama_sample_top_k(_llamaCtx, &cur, top_k, 1);
                    llama_sample_top_p(_llamaCtx, &cur, top_p, 1);
                    llama_sample_temperature(_llamaCtx, &cur, temp);
                    llama_token new_tok = llama_sample_token(_llamaCtx, &cur);

                    if (new_tok == llama_token_eos(_llamaModel)) { break; }

                    // Append and evaluate next
                    last_tokens.push_back(new_tok);
                    if (llama_eval(_llamaCtx, &new_tok, 1, (int)prompt_tokens.size() + i, (int)MAX(1, _threads)) != 0) {
                        break;
                    }

                    // Detokenize piece and append
                    std::string piece = llama_token_to_piece(_llamaCtx, new_tok);
                    out += piece;
                }

                NSString *result = [NSString stringWithUTF8String:out.c_str()];
                _isGenerating = NO;
                if (![op isCancelled] && completion) {
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(result, nil); });
                }
                return; // Finished with llama.cpp path
            }
        }
#endif

        // LLM inference placeholder: if a valid model path exists, this is where you would run llama.cpp
        // using _modelPath, _threads, and _temperature to produce a context-aware rewrite.
        // For now, we keep the improved heuristic path below. Replace this block with real inference calls.
        BOOL hasModel = (_modelPath.length > 0);
        (void)hasModel; // silence unused warning if not used yet

        NSString *modeHeader = [mode isEqualToString:@"Polish"] ? @"Polish" : @"Fix";
        NSString *processed = [input copy];

        @autoreleasepool {
            UITextChecker *checker = [[UITextChecker alloc] init];
            NSString *languageToUse = language.length > 0 ? language : @"en_US";
            NSRange fullRange = NSMakeRange(0, processed.length);

            NSArray<NSString *> *tokens = [processed componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSMutableArray<NSString *> *rebuilt = [NSMutableArray arrayWithCapacity:tokens.count];

            for (NSString *token in tokens) {
                if (token.length == 0) { [rebuilt addObject:token]; continue; }
                NSRange miss = [checker rangeOfMisspelledWordInString:token range:NSMakeRange(0, token.length) startingAt:0 wrap:NO language:languageToUse];
                if (miss.location == NSNotFound) {
                    [rebuilt addObject:token];
                    continue;
                }
                NSArray<NSString *> *guesses = [checker guessesForWordRange:miss inString:token language:languageToUse] ?: @[];
                BOOL inputHadHyphen = [token containsString:@"-"];
                if (!inputHadHyphen) {
                    NSPredicate *noHyphen = [NSPredicate predicateWithBlock:^BOOL(NSString *g, NSDictionary *_) {
                        return [g rangeOfString:@"-"].location == NSNotFound;
                    }];
                    guesses = [guesses filteredArrayUsingPredicate:noHyphen];
                }

                // Contraction map
                static NSDictionary *contr;
                static dispatch_once_t once;
                dispatch_once(&once, ^{
                    contr = @{
                        @"wudnt": @"wouldn't", @"wouldnt": @"wouldn't",
                        @"dont": @"don't", @"cant": @"can't", @"wont": @"won't",
                        @"shouldnt": @"shouldn't", @"couldnt": @"couldn't",
                        @"im": @"I'm", @"ive": @"I've", @"ill": @"I'll", @"id": @"I'd",
                        @"youre": @"you're", @"theyre": @"they're", @"isnt": @"isn't",
                        @"seeyo": @"see you"
                    };
                });

                NSString *lower = token.lowercaseString;
                NSString *replacement = contr[lower];
                if (!replacement) {
                    // Try best split into two valid words
                    NSString *best = nil;
                    for (NSUInteger i = 1; i < token.length; i++) {
                        NSString *left = [token substringToIndex:i];
                        NSString *right = [token substringFromIndex:i];
                        NSRange missL = [checker rangeOfMisspelledWordInString:left range:NSMakeRange(0, left.length) startingAt:0 wrap:NO language:languageToUse];
                        NSRange missR = [checker rangeOfMisspelledWordInString:right range:NSMakeRange(0, right.length) startingAt:0 wrap:NO language:languageToUse];
                        if (missL.location == NSNotFound && missR.location == NSNotFound) {
                            best = [NSString stringWithFormat:@"%@ %@", left, right];
                            break;
                        }
                    }
                    if (best) {
                        replacement = best;
                    } else if (guesses.count > 0) {
                        replacement = guesses.firstObject;
                    }
                }

                if (replacement) {
                    // Preserve casing (first letter / all caps)
                    unichar first = [token characterAtIndex:0];
                    BOOL isFirstUpper = [[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember:first];
                    BOOL isAllUpper = [token.uppercaseString isEqualToString:token];
                    if (isAllUpper) {
                        replacement = replacement.uppercaseString;
                    } else if (isFirstUpper && replacement.length > 0) {
                        replacement = [replacement stringByReplacingCharactersInRange:NSMakeRange(0, 1) withString:[[replacement substringToIndex:1] uppercaseString]];
                    }
                    [rebuilt addObject:replacement];
                } else {
                    [rebuilt addObject:token];
                }
            }

            processed = [rebuilt componentsJoinedByString:@" "];
        }

        if ([modeHeader isEqualToString:@"Polish"]) {
            NSString *trimmed = [processed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSMutableString *normalized = [trimmed mutableCopy];
            while ([normalized containsString:@"  "]) {
                [normalized replaceOccurrencesOfString:@"  " withString:@" " options:0 range:NSMakeRange(0, normalized.length)];
            }
            if (normalized.length > 0) {
                unichar c = [normalized characterAtIndex:0];
                if ([[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:c]) {
                    NSString *first = [[normalized substringToIndex:1] uppercaseString];
                    [normalized replaceCharactersInRange:NSMakeRange(0,1) withString:first];
                }
                unichar last = [normalized characterAtIndex:normalized.length - 1];
                NSCharacterSet *punct = [NSCharacterSet characterSetWithCharactersInString:@".!?…"];
                if (![punct characterIsMember:last]) {
                    [normalized appendString:@"."];
                }
            }
            processed = normalized;
        } else {
            // For Fix, optionally capitalize first letter to improve readability
            if (processed.length > 0) {
                unichar c = [processed characterAtIndex:0];
                if ([[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:c]) {
                    processed = [processed stringByReplacingCharactersInRange:NSMakeRange(0, 1)
                                                                   withString:[[processed substringToIndex:1] uppercaseString]];
                }
            }
        }

        _isGenerating = NO;

        if (![op isCancelled] && completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(processed, nil);
            });
        }
    }];

    [_opQueue addOperation:op];
}

- (void)cancelCurrentRewrite {
    [_opQueue cancelAllOperations];
}

- (void)dealloc {
#if LLAMA_BRIDGE_AVAILABLE
    if (_llamaCtx) { llama_free(_llamaCtx); _llamaCtx = NULL; }
    if (_llamaModel) { llama_free_model(_llamaModel); _llamaModel = NULL; }
    llama_backend_free();
#endif
}

@end





