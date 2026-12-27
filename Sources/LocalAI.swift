import Foundation
import llama

/// A small AI model that runs on the phone's processor. No account, no key, no internet once downloaded.
final class LocalAI {
    enum Problem: LocalizedError {
        case load, tooLong, run
        var errorDescription: String? {
            switch self {
            case .load: return "I couldn't load the AI model. Try deleting it and downloading it again."
            case .tooLong: return "That was too long for me."
            case .run: return "The AI stopped unexpectedly."
            }
        }
    }

    private let queue = DispatchQueue(label: "pika.ai", qos: .userInitiated)
    private let path: String
    private var model: OpaquePointer?

    init(path: String) {
        self.path = path
        llama_backend_init()
    }

    deinit { if let model { llama_model_free(model) } }

    func answer(_ question: String, history: [(user: String, pika: String)],
                done: @escaping (Result<String, Error>) -> Void) {
        queue.async { done(Result { try self.run(question, history) }) }
    }

    /// Frees the model's memory, for when iOS says it's running low.
    func unload() {
        queue.async {
            if let model = self.model { llama_model_free(model) }
            self.model = nil
        }
    }

    private func load() throws -> OpaquePointer {
        if let model { return model }
        var params = llama_model_default_params()
        params.n_gpu_layers = 0 // the iPhone XR's graphics chip lacks features the library prefers
        guard let loaded = llama_model_load_from_file(path, params) else { throw Problem.load }
        model = loaded
        return loaded
    }

    private func prompt(_ question: String, _ history: [(user: String, pika: String)]) -> String {
        func clean(_ s: String) -> String { s.replacingOccurrences(of: "<|", with: "") }
        var p = "<|im_start|>system\nYou are Pika, a friendly voice assistant in a pair of glasses. "
        p += "Answer in one or two short sentences of plain English. If you aren't sure, say so.<|im_end|>\n"
        for turn in history.suffix(2) {
            p += "<|im_start|>user\n\(clean(turn.user))<|im_end|>\n<|im_start|>assistant\n\(clean(turn.pika))<|im_end|>\n"
        }
        return p + "<|im_start|>user\n\(clean(question))<|im_end|>\n<|im_start|>assistant\n"
    }

    private func run(_ question: String, _ history: [(user: String, pika: String)]) throws -> String {
        let model = try load()
        let vocab = llama_model_get_vocab(model)
        let contextSize: Int32 = 1024, longest: Int32 = 120

        var params = llama_context_default_params()
        params.n_ctx = UInt32(contextSize)
        params.n_batch = UInt32(contextSize)
        params.n_threads = 2
        params.n_threads_batch = 2
        params.offload_kqv = false
        guard let context = llama_init_from_model(model, params) else { throw Problem.load }
        defer { llama_free(context) }

        let text = prompt(question, history)
        var tokens = [llama_token](repeating: 0, count: Int(contextSize))
        let count = llama_tokenize(vocab, text, Int32(text.utf8.count), &tokens, contextSize, false, true)
        guard count > 0, count + longest < contextSize else { throw Problem.tooLong }
        tokens.removeLast(tokens.count - Int(count))

        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw Problem.run }
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_penalties(64, 1.1, 0, 0))
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.5))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)))

        var ok = tokens.withUnsafeMutableBufferPointer {
            llama_decode(context, llama_batch_get_one($0.baseAddress, count)) == 0
        }
        var bytes: [UInt8] = []
        for _ in 0..<longest {
            guard ok else { throw Problem.run }
            var token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            var piece = [CChar](repeating: 0, count: 256)
            let length = llama_token_to_piece(vocab, token, &piece, 256, 0, false)
            if length > 0 { bytes += piece[0..<Int(length)].map { UInt8(bitPattern: $0) } }
            ok = llama_decode(context, llama_batch_get_one(&token, 1)) == 0
        }
        let answer = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? "I don't have an answer for that." : answer
    }
}
