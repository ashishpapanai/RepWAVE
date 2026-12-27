#include "Inference.h"
#include "Catalog.hpp"
#if __has_include(<llama/llama.h>)
#include <llama/llama.h>
#else
#include <llama.h>
#endif
#include <memory>
#include <cstring>
#include <mutex>
#include <vector>
#include <string>

// One cached model so repeated plans and swaps don't reload weights from disk.
namespace {
std::mutex lock;
std::string loaded_path;
llama_model *cached = nullptr;

llama_model *model_for(const char *path) {
    static std::once_flag once;
    std::call_once(once, [] { llama_backend_init(); });
    if (cached && loaded_path == path) return cached;
    if (cached) { llama_model_free(cached); cached = nullptr; loaded_path.clear(); }
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = 99;   // Metal; falls back to CPU where unavailable
    cached = llama_model_load_from_file(path, mp);
    if (cached) loaded_path = path;
    return cached;
}
}

void repwave_unload(void) {
    std::lock_guard<std::mutex> guard(lock);
    if (cached) llama_model_free(cached);
    cached = nullptr; loaded_path.clear();
}

int repwave_complete(const char *path, const char *prompt, const char *grammar, int max_tokens, int n_ctx, char *output, int capacity) try {
    if (!path || !*path || !prompt || !grammar || capacity < 2) return 7;
    std::lock_guard<std::mutex> guard(lock);
    auto model = model_for(path);
    if (!model) return 1;
    auto cp = llama_context_default_params();
    cp.n_ctx = n_ctx; cp.n_batch = n_ctx; cp.n_ubatch = 256;
    cp.n_threads = cp.n_threads_batch = 4;
    std::unique_ptr<llama_context, decltype(&llama_free)> ctx(llama_init_from_model(model, cp), llama_free);
    if (!ctx) return 2;
    auto vocab = llama_model_get_vocab(model);
    std::vector<llama_token> tokens(n_ctx);
    int count = llama_tokenize(vocab, prompt, std::strlen(prompt), tokens.data(), tokens.size(), false, true);
    if (count < 1 || count + max_tokens > n_ctx) return 3;
    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> chain(
        llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
    auto rule = llama_sampler_init_grammar(vocab, grammar, "root");
    if (!rule || !chain) return 4;
    llama_sampler_chain_add(chain.get(), rule);
    llama_sampler_chain_add(chain.get(), llama_sampler_init_greedy());
    auto batch = llama_batch_get_one(tokens.data(), count);
    if (llama_decode(ctx.get(), batch) != 0) return 5;
    std::string text;
    for (int i = 0; i < max_tokens; ++i) {
        llama_token next = llama_sampler_sample(chain.get(), ctx.get(), -1);
        if (llama_vocab_is_eog(vocab, next)) break;
        char piece[64];
        int n = llama_token_to_piece(vocab, next, piece, sizeof piece, 0, false);
        if (n < 0) return 8;
        text.append(piece, n);
        batch = llama_batch_get_one(&next, 1);
        if (llama_decode(ctx.get(), batch) != 0) return 5;
    }
    if (int(text.size()) >= capacity) return 6;
    std::memcpy(output, text.c_str(), text.size() + 1);
    return 0;
} catch (...) { return 9; }

int repwave_generate(const char *path, const char *input, char *output, int capacity) try {
    auto matches = catalog::find(input);
    if (matches.empty() || matches.size() > 9) return 10;
    auto copy = [&](const catalog::Exercise &entry) {
        // Only fixed catalog strings reach the UI.
        std::string json = "{\"name\":\"" + entry.name + "\",\"cue\":\"" + entry.cue + "\"}";
        if (capacity <= int(json.size())) return 6;
        std::memcpy(output, json.c_str(), json.size()+1);
        return 0;
    };
    if (matches.size() == 1) return copy(*matches.front());
    if (!path || !*path) return 11;
    std::string prompt = "<|im_start|>system\nSelect the best matching exercise. Reply with its number only. Choose 0 if none fits.<|im_end|>\n<|im_start|>user\n";
    prompt += input;
    for (size_t i = 0; i < matches.size(); ++i)
        prompt += "\n" + std::to_string(i+1) + ". " + matches[i]->name;
    prompt += "<|im_end|>\n<|im_start|>assistant\n";
    input = prompt.c_str();
    std::lock_guard<std::mutex> guard(lock);
    auto model = model_for(path);
    if (!model) return 1;
    auto cp = llama_context_default_params();
    cp.n_ctx = 1024;
    cp.n_batch = 1024;
    cp.n_ubatch = 64;
    cp.n_threads = cp.n_threads_batch = 3;
    std::unique_ptr<llama_context, decltype(&llama_free)> ctx(
        llama_init_from_model(model, cp), llama_free);
    if (!ctx) return 2;
    auto vocab = llama_model_get_vocab(model);
    std::vector<llama_token> tokens(880);
    int count = llama_tokenize(vocab, input, std::strlen(input), tokens.data(), tokens.size(), false, true);
    if (count < 1) return 3;
    auto batch = llama_batch_get_one(tokens.data(), count);
    std::string grammar = "root ::= [0-" + std::to_string(matches.size()) + "]";
    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> chain(
        llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
    auto rule = llama_sampler_init_grammar(vocab, grammar.c_str(), "root");
    if (!rule || !chain) return 4;
    llama_sampler_chain_add(chain.get(), rule);
    llama_sampler_chain_add(chain.get(), llama_sampler_init_greedy());
    if (llama_decode(ctx.get(), batch) != 0) return 5;
    auto next = llama_sampler_sample(chain.get(), ctx.get(), -1);
    char piece[8];
    int n = llama_token_to_piece(vocab, next, piece, sizeof piece, 0, false);
    if (n != 1 || piece[0] < '1' || piece[0] > '0' + int(matches.size())) return 10;
    return copy(*matches[piece[0] - '1']);
} catch (...) { return 9; }
