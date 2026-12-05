import Foundation
@main struct Driver {
    static func main() {
        precondition(IdleRetryPolicy.delay(failures: 0, unit: 0.5) == 0)
        for failure in 1...100 {
            let low = IdleRetryPolicy.delay(failures: failure, unit: 0)
            let high = IdleRetryPolicy.delay(failures: failure, unit: 1)
            precondition(low > 0 && low <= high && high <= 60)
        }
        precondition(IdleRetryPolicy.delay(failures: 1, unit: 1) < IdleRetryPolicy.delay(failures: 2, unit: 0))
        precondition(IdleRetryPolicy.delay(failures: 1, unit: -1) == IdleRetryPolicy.delay(failures: 1, unit: 0))
        precondition(IdleRetryPolicy.delay(failures: 1, unit: 2) == IdleRetryPolicy.delay(failures: 1, unit: 1))
        print("Bounded exponential IDLE backoff and jitter extremes passed")
    }
}
