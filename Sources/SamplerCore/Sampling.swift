import Foundation

public enum Sampling {
    public static func take() -> RawSample {
        RawSample(
            takenAtNs: clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW),
            system: SystemSampler.sample(),
            processes: ProcessSampler.sampleAll()
        )
    }
}
