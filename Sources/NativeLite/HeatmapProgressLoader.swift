import Foundation

/// Fetches independent 60-symbol requests and coalesces their UI delivery.
/// Cancellation discards pending updates and cancels the outstanding children.
enum HeatmapProgressLoader {
    struct Report {
        var received=0
        var failedBatches=0
        var publications=0
    }
    @MainActor private final class Progress {
        private var pending:[String:Quote]=[:]
        private var timer:Task<Void,Never>?
        private var last=DispatchTime.now().uptimeNanoseconds
        private var first=true
        private(set) var publications=0
        private let callback:@MainActor ([String:Quote])->Void
        init(_ callback:@escaping @MainActor ([String:Quote])->Void) { self.callback=callback }
        func add(_ batch:[String:Quote]) {
            guard !batch.isEmpty else { return }
            pending.merge(batch) { old,new in new.sourceTime>=old.sourceTime ? new : old }
            if first { first=false; flush(); return }
            guard timer==nil else { return }
            let interval:UInt64=120_000_000
            let elapsed=DispatchTime.now().uptimeNanoseconds-last
            if elapsed>=interval { flush(); return }
            timer=Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds:interval-elapsed) } catch { return }
                guard !Task.isCancelled else { return }
                self?.timer=nil
                self?.flush()
            }
        }
        private func flush() {
            guard !pending.isEmpty else { return }
            let batch=pending
            pending=[:]; last=DispatchTime.now().uptimeNanoseconds
            publications+=1
            callback(batch)
        }
        func finish(cancelled:Bool) {
            timer?.cancel(); timer=nil
            if cancelled { pending=[:] } else { flush() }
        }
    }
    @MainActor static func fetch(_ symbols:[String],
        request:@escaping ([String]) async throws -> [String:Quote] = { try await MarketService.quotes($0) },
        progress:@escaping @MainActor ([String:Quote])->Void) async -> Report {
        let batches=stride(from:0,to:symbols.count,by:60).map { Array(symbols[$0..<min($0+60,symbols.count)]) }
        let delivery=Progress(progress)
        var report=Report()
        await withTaskCancellationHandler {
          await withTaskGroup(of:([String:Quote]?,Int).self) { group in
            var next=0
            func start(_ index:Int) {
                let batch=batches[index]
                group.addTask {
                    guard !Task.isCancelled else { return (nil,index) }
                    return (try? await request(batch),index)
                }
            }
            while next<min(10,batches.count) && !Task.isCancelled { start(next); next+=1 }
            for await (result,_) in group {
                guard !Task.isCancelled else { group.cancelAll(); break }
                if let result {
                    report.received+=result.count
                    delivery.add(result)
                } else { report.failedBatches+=1 }
                if next<batches.count { start(next); next+=1 }
            }
          }
        } onCancel: {
            Task { @MainActor in delivery.finish(cancelled:true) }
        }
        delivery.finish(cancelled:Task.isCancelled)
        report.publications=delivery.publications
        return report
    }
}
