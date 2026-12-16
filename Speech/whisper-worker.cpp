// One warmed worker. Native-endian frames on private pipes,
// no files, sockets or persistent transcript. Keep weights hot across utterances.
#include <whisper.h>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

static bool reply(const std::string &text) {
    const uint32_t bytes = text.size();
    return fwrite(&bytes, sizeof bytes, 1, stdout) == 1 &&
           fwrite(text.data(), 1, bytes, stdout) == bytes && fflush(stdout) == 0;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    auto config = whisper_context_default_params();
    auto *ctx = whisper_init_from_file_with_params(argv[1], config);
    if (!ctx || !reply("ready")) return 2;
    uint32_t n;
    while (fread(&n, sizeof n, 1, stdin) == 1) {
        if (!n || n > WHISPER_SAMPLE_RATE * 28) break;
        std::vector<float> pcm(n);
        if (fread(pcm.data(), sizeof(float), n, stdin) != n) break;
        auto params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
        params.n_threads = 4;
        // Keep padding after speech, without encoding 30 seconds for "scroll down".
        params.audio_ctx = std::min(1500, std::max(450, int(n / 320) + 180));
        params.print_realtime = params.print_progress = params.print_timestamps = false;
        params.no_context = params.no_timestamps = params.single_segment = true;
        params.language = "en";
        params.suppress_nst = true;
        params.temperature_inc = 0;
        // A list of app names primed short clips to loop ("Open Gmail" x50).
        // Decode each turn independently and bound the cost of runaway text.
        params.max_tokens = std::max(32, int(n / 1600));
        if (whisper_full(ctx, params, pcm.data(), n) != 0) return 3;
        std::string out;
        for (int i = 0; i < whisper_full_n_segments(ctx); i++) {
            if (whisper_full_get_segment_no_speech_prob(ctx, i) > 0.55f) continue;
            // Never execute a truncated instruction as a complete request.
            if (whisper_full_n_tokens(ctx, i) >= params.max_tokens) {
                out = "[unclear]";
                break;
            }
            out += whisper_full_get_segment_text(ctx, i);
        }
        if (!reply(out)) break;
    }
    whisper_free(ctx);
}
