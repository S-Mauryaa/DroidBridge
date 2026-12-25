import SwiftUI
import DroidBridgeCore

struct TransferDrawerView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var manager: TransferManager

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            summaryBar

            if viewModel.showTransferDrawer {
                Divider()
                expandedQueue
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(DroidTheme.chromeBackground)
    }

    private var summaryBar: some View {
        let activeCount = manager.activeJobs.count
        let speed = manager.currentSpeedBytesPerSecond
        let activeJob = manager.jobs.first(where: { $0.status == .active })

        return HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    viewModel.showTransferDrawer.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.showTransferDrawer ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)

                    if let job = activeJob {
                        ProgressView()
                            .controlSize(.mini)
                        Text(job.itemName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: 220, alignment: .leading)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(job.direction.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else if activeCount > 0 {
                        Text("\(activeCount) queued transfer\(activeCount == 1 ? "" : "s")")
                            .font(.system(size: 12, weight: .medium))
                    } else if !manager.jobs.isEmpty {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(DroidTheme.androidGreen)
                            .font(.system(size: 12))
                        Text("\(manager.jobs.count) transfer\(manager.jobs.count == 1 ? "" : "s") in history")
                            .font(.system(size: 12, weight: .medium))
                    } else {
                        Image(systemName: "arrow.left.arrow.right.circle")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                        Text("Ready for high-speed transfers · No file size limit")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            if let job = activeJob {
                ProgressView(value: job.fractionCompleted)
                    .progressViewStyle(.linear)
                    .tint(job.direction == .toAndroid ? DroidTheme.androidGreen : DroidTheme.macBlue)
                    .frame(width: 140)

                Text(DroidFormatters.speed(speed))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(job.direction == .toAndroid ? DroidTheme.androidGreen : DroidTheme.macBlue)
                    .frame(minWidth: 74, alignment: .trailing)

                if let eta = job.etaSeconds {
                    Text("ETA \(DroidFormatters.eta(eta))")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if activeCount > 1 {
                Text("\(activeCount) active")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(DroidTheme.macBlue))
            }

            if !manager.jobs.isEmpty && activeCount == 0 {
                Button("Clear") {
                    manager.clearFinished()
                }
                .controlSize(.mini)
            } else if activeCount > 0 {
                Button("Cancel All") {
                    manager.cancelAll()
                }
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var expandedQueue: some View {
        Group {
            if manager.jobs.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tray")
                        .foregroundStyle(.tertiary)
                    Text("Drag files between Mac and Android to start transferring.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(manager.jobs) { job in
                            TransferJobRow(job: job, viewModel: viewModel, manager: manager)
                        }
                    }
                    .padding(10)
                }
                .frame(height: min(220, max(78, CGFloat(manager.jobs.count) * 62 + 20)))
            }
        }
        .background(DroidTheme.canvasBackground)
    }
}

private struct TransferJobRow: View {
    let job: TransferJob
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var manager: TransferManager

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(statusColor.opacity(0.13))
                    .frame(width: 34, height: 34)
                Image(systemName: directionIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(statusColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(job.itemName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(job.direction.title)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(job.direction == .toAndroid ? DroidTheme.androidGreen : DroidTheme.macBlue)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill((job.direction == .toAndroid ? DroidTheme.androidGreen : DroidTheme.macBlue).opacity(0.12)))
                    if let sub = job.currentSubFile, job.status == .active, sub != job.itemName {
                        Text(sub)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    statusLabel
                }

                if job.status == .active || job.status == .queued {
                    ProgressView(value: job.fractionCompleted)
                        .progressViewStyle(.linear)
                        .tint(statusColor)
                }

                HStack(spacing: 10) {
                    Text(byteSummary)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)

                    if job.status == .active {
                        Text(DroidFormatters.speed(job.bytesPerSecond))
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(statusColor)
                        if let eta = job.etaSeconds {
                            Text("ETA \(DroidFormatters.eta(eta))")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    } else if job.status == .completed {
                        Text("Avg \(DroidFormatters.speed(job.averageBytesPerSecond))")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(DroidTheme.androidGreen)
                        if let start = job.startedAt, let end = job.completedAt {
                            Text("in \(DroidFormatters.duration(end.timeIntervalSince(start)))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    } else if case .failed(let msg) = job.status {
                        Text(msg)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }

            HStack(spacing: 4) {
                switch job.status {
                case .queued, .preparing, .active:
                    Button {
                        manager.cancel(jobID: job.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel transfer")
                case .completed:
                    if job.direction == .toMac {
                        Button {
                            viewModel.revealInFinder(job.destinationPath)
                        } label: {
                            Image(systemName: "magnifyingglass.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Reveal in Finder")
                    }
                case .cancelled, .failed:
                    Button {
                        manager.retry(jobID: job.id)
                    } label: {
                        Image(systemName: "arrow.clockwise.circle")
                            .foregroundStyle(DroidTheme.macBlue)
                    }
                    .buttonStyle(.plain)
                    .help("Retry transfer")
                    Button {
                        manager.removeJob(id: job.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove from list")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DroidTheme.elevatedCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(DroidTheme.borderSubtle, lineWidth: 1)
                )
        )
    }

    private var statusColor: Color {
        switch job.status {
        case .completed: return DroidTheme.androidGreen
        case .failed: return .red
        case .cancelled: return .secondary
        case .active, .preparing, .queued:
            return job.direction == .toAndroid ? DroidTheme.androidGreen : DroidTheme.macBlue
        }
    }

    private var directionIcon: String {
        switch job.status {
        case .completed: return "checkmark"
        case .failed: return "exclamationmark.triangle"
        case .cancelled: return "slash.circle"
        default:
            return job.direction == .toAndroid ? "arrow.up.right" : "arrow.down.left"
        }
    }

    private var statusLabel: some View {
        Group {
            switch job.status {
            case .queued:
                Text("Queued").foregroundStyle(.secondary)
            case .preparing:
                Text("Preparing…").foregroundStyle(.secondary)
            case .active:
                Text("\(Int((job.fractionCompleted * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
            case .completed:
                Text("Done").foregroundStyle(DroidTheme.androidGreen)
            case .cancelled:
                Text("Cancelled").foregroundStyle(.secondary)
            case .failed:
                Text("Failed").foregroundStyle(.red)
            }
        }
        .font(.system(size: 11, weight: .semibold))
    }

    private var byteSummary: String {
        if job.totalBytes == 0 && job.transferredBytes == 0 {
            return job.isDirectory ? "Folder" : "0 B"
        }
        if job.status == .completed {
            return DroidFormatters.byteSize(max(job.totalBytes, job.transferredBytes))
        }
        return "\(DroidFormatters.byteSize(job.transferredBytes)) / \(DroidFormatters.byteSize(max(job.totalBytes, job.transferredBytes)))"
    }
}
