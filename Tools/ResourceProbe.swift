import Compression
import Darwin
import Foundation

// Compare storage strategies on one 6-minute, 44.1 kHz, 16-bit stereo payload.
// A repeated music-like block makes lossless compression repeatable on every run.
let seconds = 360
let frames = 44_100 * seconds
let blockFrames = 32_768
let iterationCount = (frames + blockFrames - 1) / blockFrames
let mode = CommandLine.arguments[1]
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let start = Date()
func residentBytes() -> UInt64 {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return status == KERN_SUCCESS ? UInt64(info.resident_size) : 0
}
func payload(_ count: Int) -> Data {
    var bytes = Data(count: count * 4)
    bytes.withUnsafeMutableBytes { (storage: UnsafeMutableRawBufferPointer) in
        for frame in 0..<count {
            let t = Double(frame) / 44_100
            let sample = Int16((sin(t * 440 * .pi) + sin(t * 660 * .pi) * 0.35) * 7000)
            storage.storeBytes(of: sample.littleEndian, toByteOffset: frame * 4, as: Int16.self)
            storage.storeBytes(of: (sample / 2).littleEndian, toByteOffset: frame * 4 + 2, as: Int16.self)
        }
    }
    return bytes
}
let initial = residentBytes()
let block = payload(blockFrames)
let remainder = payload(frames % blockFrames)
let manager = FileManager.default
guard manager.createFile(atPath: destination.path, contents: nil) else { exit(3) }
let handle = try FileHandle(forWritingTo: destination)
switch mode {
case "all":
    var buffer = Data()
    buffer.reserveCapacity(frames * 4)
    for index in 0..<iterationCount {
        buffer.append(index == iterationCount - 1 ? remainder : block)
    }
    try handle.write(contentsOf: buffer)
case "stream":
    for index in 0..<iterationCount {
        try handle.write(contentsOf: index == iterationCount - 1 ? remainder : block)
    }
case "compress":
    var scratch = Data(count: block.count + 4096)
    for index in 0..<iterationCount {
        let current = index == iterationCount - 1 ? remainder : block
        let length = scratch.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            current.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
                compression_encode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, out.count,
                                          input.bindMemory(to: UInt8.self).baseAddress!, input.count, nil, COMPRESSION_LZFSE)
            }
        }
        guard length > 0 else { exit(4) }
        let decoded = Data(count: current.count)
        var decodedCopy = decoded
        let restored = decodedCopy.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            scratch.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
                compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, out.count,
                                          input.bindMemory(to: UInt8.self).baseAddress!, length, nil, COMPRESSION_LZFSE)
            }
        }
        guard restored == current.count && decodedCopy == current else { exit(5) }
        var prefix = UInt32(length).littleEndian
        try handle.write(contentsOf: Data(bytes: &prefix, count: 4))
        try handle.write(contentsOf: scratch.prefix(length))
    }
default: exit(2)
}
try handle.close()
let stats: [String: Any] = [
    "mode": mode, "initial_rss": initial, "final_rss": residentBytes(),
    "seconds": Date().timeIntervalSince(start),
    "logical_bytes": (try manager.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.uint64Value ?? 0
]
let json = try JSONSerialization.data(withJSONObject: stats, options: [.sortedKeys])
print(String(decoding: json, as: UTF8.self))
