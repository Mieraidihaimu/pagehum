import AVFoundation
import SwiftData
import Testing
@testable import Pagehum

@MainActor
@Suite(.serialized)
struct OfflineAudioTests {
    @Test
    func oldNarrationRemainsRemovableButCannotPlayOrResume() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let item = try fixture.add("Old download")
        let request = fixture.model.offlineRequest(for: item)
        let folder = fixture.directory.appendingPathComponent(request.legacyID)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "request": ["id": request.legacyID, "textID": request.textID, "voice": request.voice,
                        "title": item.title, "sentences": ["Raw code"], "offsets": [0], "codeBlocks": [:]] as [String: Any],
            "completed": [0], "userPaused": false
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        let restored = OfflineAudioStore(directory: fixture.directory)
        let legacy = try #require(restored.record(request.legacyID))
        #expect(legacy.userPaused)
        #expect(restored.readyRequest(textID: request.textID, preferredVoice: request.voice) == nil)
        #expect((await restored.storageByArticle()[request.textID] ?? 0) > 0)
        try restored.remove(request.legacyID)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test
    func savesUnopenedEPUBWithAnnouncementsAndRestoresItsSpeechMappings() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let prose = "A claim [1]."
        let code = "let value = 42"
        let table = "Name\tValue\nAnswer\t42"
        let document = ReaderDocumentBuilder.epub(
            title: "Book", articleHTML: "<article></article>",
            projectedBlocks: [
                .init(id: "intro", kind: .prose, isSpeakable: true, text: prose),
                .init(id: "listing", kind: .code, isSpeakable: false, text: code),
                .init(id: "data", kind: .table, isSpeakable: true, text: table),
                .init(id: "citation", kind: .prose, isSpeakable: true, text: "[2]")
            ], byline: nil, language: nil, direction: nil
        )
        let item = PlaylistItem(title: "Book", sourceType: "epub", fullText: document.plainText,
                                readerDocumentData: try JSONEncoder().encode(document))
        fixture.container.mainContext.insert(item)
        try fixture.container.mainContext.save()
        let id = fixture.model.offlineAudioID(for: item)
        fixture.model.saveAudioOffline([item])
        try await fixture.wait { fixture.store.record(id)?.isReady == true }

        let restored = OfflineAudioStore(directory: fixture.directory)
        let request = try #require(restored.record(id)?.request)
        let announcements = ["Code, one line.", "Table, 2 columns and 2 rows."]
        #expect(request.sentences == [prose] + announcements + ["[2]"])
        #expect(restored.load(id: id, index: 3) != nil)
        #expect(request.offsets == document.blocks.map { $0.rangeUTF16.location })
        #expect(fixture.engine.calls == ["A claim."] + announcements)
        let reader = ReaderModel(loadModelOnInit: false, schedulerPlayer: OfflineTestPlayer(), offlineStore: restored)
        defer { reader.stop() }
        reader.modelContext = fixture.container.mainContext
        try #require(reader.openLibraryItem(item))
        #expect(reader.isCurrentAudioSaved)
        #expect(reader.codeBlock(at: 1)?.source == code)
        #expect(reader.tableBlock(at: 2)?.rawText == table)
        #expect(reader.spokenText(for: 0) == "A claim.")
    }

    @Test
    func playbackCacheAndExplicitSavesHaveIndependentSizesAndRemoval() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let item = try fixture.add("Keep offline")
        let request = fixture.model.offlineRequest(for: item)
        _ = try fixture.store.register(request)
        _ = try fixture.store.save(OfflineTestEngine.audio(), id: request.id, index: 0)
        let sizes = await fixture.store.storageByArticle()
        #expect((sizes[request.textID] ?? 0) > 0)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AudioDiskCache(directory: directory)
        cache.store(text: "Cache", voiceKey: "voice", buffer: OfflineTestEngine.audio().buffer, tokens: nil)
        #expect(cache.contains(text: "Cache", voiceKey: "voice"))
        let before = await cache.usage()
        #expect(before.bytes > 0)
        #expect(before.audioFiles == 1)
        try await cache.clear()
        #expect(await cache.usage().bytes == 0)
        #expect(await fixture.store.storageByArticle() == sizes)
        #expect(fixture.store.load(id: request.id, index: 0) != nil)
        try fixture.store.remove(request.id)
        #expect(await fixture.store.storageByArticle().isEmpty)
    }

    @Test
    func savesBulkArticlesAndPlaysWholeQueueWithoutAnEngineInBackground() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let articles = try ["First", "Second", "Third"].map { try fixture.add($0) }
        fixture.model.saveAudioOffline(articles)
        try await fixture.wait {
            articles.allSatisfy { fixture.model.offlineAudio.progress[fixture.model.offlineAudioID(for: $0)]?.state == .ready }
        }
        #expect(fixture.store.allRecords().allSatisfy { $0.isReady })
        let savedCount = fixture.engine.calls.count

        // Reopen durable manifests, disable inference, and start a cold player in the background.
        let restored = OfflineAudioStore(directory: fixture.directory)
        let player = OfflineTestPlayer()
        var inferenceCalls = 0
        let model = ReaderModel(loadModelOnInit: false, schedulerPlayer: player, audioGenerator: { _, _ in
            inferenceCalls += 1
            return nil
        }, fallbackSpeechEngine: nil, offlineStore: restored, applicationIsActive: { false })
        model.modelContext = fixture.container.mainContext
        model.speed = 2.25
        defer { model.listeningQueue.end(); model.stop() }
        model.listeningQueue.enqueue(articles)
        try #require(model.isPlaying)
        #expect(!model.isModelLoaded)
        #expect(model.isCurrentAudioSaved)
        #expect(model.speed == 2.25)
        for article in articles {
            try await fixture.wait { model.currentPlaylistItemID == article.persistentModelID && model.isPlaying }
            for expectedIndex in model.sentences.indices {
                #expect(model.currentSentenceIndex == expectedIndex)
                try #require(player.count > 0)
                player.completeNext()
            }
            #expect(article.progressPercent == 1)
        }
        try await fixture.wait { !model.listeningQueue.isActive }
        #expect(inferenceCalls == 0)
        #expect(fixture.engine.calls.count == savedCount)
        #expect(model.listeningQueue.failure == nil)
        #expect(!model.isWaitingForOfflineAudio)
    }

    @Test
    func partialSavesResumeAfterRelaunchWithoutRepeatingSavedSentences() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let item = try fixture.add("Resumable")
        let request = fixture.model.offlineRequest(for: item)
        _ = try fixture.store.register(request)
        _ = try fixture.store.save(OfflineTestEngine.audio(), id: request.id, index: 0)
        fixture.store.pause(request.id)
        let reopened = OfflineAudioStore(directory: fixture.directory)
        var generated: [String] = []
        let manager = OfflineAudioManager(store: reopened, canPrepare: { true }, generate: { text, _ in
            generated.append(text)
            return OfflineTestEngine.audio()
        })
        #expect(manager.progress[request.id]?.state == .paused)
        manager.enqueue([request, request])
        try await fixture.wait { manager.progress[request.id]?.state == .ready }
        #expect(generated == Array(request.sentences.dropFirst()))
        #expect(reopened.record(request.id)?.completed.count == request.sentences.count)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path).count == 1)
    }

    @Test
    func failedSentenceDoesNotMarkArticleReadyAndRetryKeepsCheckpoint() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let request = fixture.model.offlineRequest(for: try fixture.add("Retry"))
        var shouldFail = true
        var generated: [String] = []
        let manager = OfflineAudioManager(store: fixture.store, canPrepare: { true }, generate: { text, _ in
            generated.append(text)
            if shouldFail && text == request.sentences[1] { return nil }
            return OfflineTestEngine.audio()
        })
        manager.enqueue([request])
        try await fixture.wait { manager.progress[request.id]?.state == .failed }
        #expect(fixture.store.record(request.id)?.completed.count == 1)
        #expect(fixture.store.readyRequest(textID: request.textID, preferredVoice: request.voice) == nil)
        shouldFail = false
        generated = []
        manager.enqueue([request])
        try await fixture.wait { manager.progress[request.id]?.state == .ready }
        #expect(generated == Array(request.sentences.dropFirst()))
    }

    @Test
    func preparationWaitsForForegroundAndPausePersistsAcrossRelaunch() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let request = fixture.model.offlineRequest(for: try fixture.add("Foreground"))
        var active = false
        var calls = 0
        let manager = OfflineAudioManager(store: fixture.store, canPrepare: { active }, generate: { _, _ in
            calls += 1
            return OfflineTestEngine.audio()
        })
        manager.enqueue([request])
        manager.suspend()
        try await Task.sleep(for: .milliseconds(30))
        #expect(calls == 0)
        #expect(manager.progress[request.id]?.state == .waitingForForeground)
        manager.pause(request.id)
        active = true
        manager.resume()
        #expect(calls == 0)
        #expect(OfflineAudioStore(directory: fixture.directory).record(request.id)?.userPaused == true)
        manager.enqueue([request])
        try await fixture.wait { manager.progress[request.id]?.state == .ready }
        #expect(calls == request.sentences.count)
    }

    @Test
    func missingFilesInvalidateReadinessAndRemovalDoesNotTouchOtherArticles() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let items = try [fixture.add("One"), fixture.add("Two")]
        fixture.model.saveAudioOffline(items)
        try await fixture.wait { fixture.store.allRecords().count == 2 && fixture.store.allRecords().allSatisfy { $0.isReady } }
        let first = fixture.model.offlineRequest(for: items[0])
        let second = fixture.model.offlineRequest(for: items[1])
        let audioFolder = fixture.directory.appendingPathComponent(first.id).appendingPathComponent("Audio")
        let clip = try #require(try FileManager.default.contentsOfDirectory(at: audioFolder, includingPropertiesForKeys: nil).first { $0.pathExtension == "m4a" })
        try FileManager.default.removeItem(at: clip)
        let reopened = OfflineAudioStore(directory: fixture.directory)
        #expect(reopened.record(first.id)?.isReady == false)
        #expect(reopened.record(second.id)?.isReady == true)
        try reopened.remove(first.id)
        #expect(reopened.record(first.id) == nil)
        #expect(reopened.load(id: second.id, index: 0) != nil)
    }

    @Test
    func offlineListGroupsVoicesIncludesPartialAndOrphanedSavesAndSortsByTitle() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let ready = try fixture.add("Alpha")
        let partial = try fixture.add("Beta")
        let removed = try fixture.add("Gamma")
        fixture.model.saveAudioOffline([ready, removed])
        try await fixture.wait { fixture.store.allRecords().count == 2 && fixture.store.allRecords().allSatisfy { $0.isReady } }
        let request = fixture.model.offlineRequest(for: ready)
        let otherVoice = OfflineAudioRequest(text: ready.fullText, title: "Older title", voice: "another-voice",
                                            sentences: request.sentences, offsets: request.offsets, codeBlocks: request.codeBlocks)
        _ = try fixture.store.register(otherVoice)
        let partialRequest = fixture.model.offlineRequest(for: partial)
        _ = try fixture.store.register(partialRequest)
        _ = try fixture.store.save(OfflineTestEngine.audio(), id: partialRequest.id, index: 0)
        fixture.store.pause(partialRequest.id)
        fixture.container.mainContext.delete(removed)
        try fixture.container.mainContext.save()

        let entries = OfflineAudioLibrary.entries(records: fixture.store.allRecords(), items: [partial, ready], preferredVoice: otherVoice.voice)
        #expect(entries.map(\.title) == ["Alpha", "Beta", "Gamma"])
        #expect(entries[0].records.count == 2)
        #expect(entries[0].displayRecord.request.id == request.id) // Prefer ready audio over an unfinished voice.
        #expect(entries[0].canPlay)
        #expect(!entries[1].isReady && !entries[1].canPlay)
        #expect(entries[1].displayRecord.completed.count == 1)
        #expect(entries[2].isReady && !entries[2].canPlay)
        #expect(entries[2].item == nil)
    }

    @Test
    func bulkOfflineSelectionPlaysReadyArticlesAndDeletesEverySelectedVoiceOnly() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let items = try ["Alpha", "Beta", "Keep"].map { try fixture.add($0) }
        fixture.model.saveAudioOffline(items)
        try await fixture.wait { fixture.store.allRecords().count == 3 && fixture.store.allRecords().allSatisfy { $0.isReady } }
        let first = fixture.model.offlineRequest(for: items[0])
        let otherVoice = OfflineAudioRequest(text: items[0].fullText, title: first.title, voice: "another-voice",
                                            sentences: first.sentences, offsets: first.offsets, codeBlocks: first.codeBlocks)
        _ = try fixture.store.register(otherVoice)
        fixture.store.pause(otherVoice.id)
        let reopened = OfflineAudioStore(directory: fixture.directory)
        let entries = OfflineAudioLibrary.entries(records: reopened.allRecords(), items: items, preferredVoice: "unavailable-voice")
        let selectedIDs = Set(entries.prefix(2).map(\.id))
        let selected = entries.filter { selectedIDs.contains($0.id) }
        let player = OfflineTestPlayer()
        var inferenceCalls = 0
        let model = ReaderModel(loadModelOnInit: false, schedulerPlayer: player, audioGenerator: { _, _ in
            inferenceCalls += 1
            return nil
        }, fallbackSpeechEngine: nil, offlineStore: reopened, applicationIsActive: { false })
        model.modelContext = fixture.container.mainContext
        defer { model.listeningQueue.end(); model.stop() }
        model.listeningQueue.enqueue(selected.filter(\.canPlay).compactMap(\.item))
        for item in items.prefix(2) {
            try await fixture.wait { model.currentPlaylistItemID == item.persistentModelID && model.isPlaying }
            for _ in model.sentences.indices { player.completeNext() }
        }
        try await fixture.wait { !model.listeningQueue.isActive }
        #expect(inferenceCalls == 0)
        #expect(items[2].progressPercent == 0)

        for entry in selected {
            for record in entry.records { model.offlineAudio.remove(record.request.id) }
        }
        let remaining = OfflineAudioStore(directory: fixture.directory).allRecords()
        #expect(remaining.count == 1)
        #expect(remaining.first?.request.textID == entries.last?.id)
        #expect(try fixture.container.mainContext.fetchCount(FetchDescriptor<PlaylistItem>()) == 3)
        #expect(selected.flatMap(\.records).allSatisfy { model.offlineAudio.progress[$0.request.id] == nil })
    }

    @Test
    func unpreparedBackgroundArticlePausesAtItsPositionInsteadOfHanging() async throws {
        let fixture = try await OfflineFixture()
        defer { fixture.cleanup() }
        let model = ReaderModel(loadModelOnInit: false, schedulerPlayer: OfflineTestPlayer(),
                                fallbackSpeechEngine: nil, offlineStore: fixture.store, applicationIsActive: { false })
        model.isModelLoaded = true
        model.prepareTextPublic("\(UUID().uuidString) has no saved audio. Another sentence.", resumeAt: 1)
        model.play()
        #expect(model.isWaitingForOfflineAudio)
        #expect(model.isPaused)
        #expect(!model.isPlaying && !model.isPreparing)
        #expect(model.currentSentenceIndex == 1)
        model.stop()
    }
}

@MainActor
private final class OfflineFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("offline-tests-\(UUID().uuidString)")
    let container: ModelContainer
    let engine = OfflineTestEngine()
    let store: OfflineAudioStore
    let model: ReaderModel
    private let savedSpeed = UserDefaults.standard.object(forKey: "playbackSpeed")
    private let savedVoice = UserDefaults.standard.object(forKey: "selectedVoice")

    init() async throws {
        container = try ModelContainer(for: PlaylistItem.self, ListeningRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        store = OfflineAudioStore(directory: directory)
        let engine = engine
        model = ReaderModel(loadModelOnInit: false, speechEngineLoader: { engine }, fallbackSpeechEngine: nil,
                            offlineStore: store, applicationIsActive: { true })
        model.modelContext = container.mainContext
        await model.loadSpeechEngine()
    }

    func add(_ title: String) throws -> PlaylistItem {
        let item = PlaylistItem(title: title, sourceType: "text", fullText: "\(UUID().uuidString) first sentence. A second sentence. A final sentence.")
        container.mainContext.insert(item)
        try container.mainContext.save()
        return item
    }

    func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }

    func cleanup() {
        model.stop()
        for record in store.allRecords() { model.offlineAudio.pause(record.request.id) }
        try? FileManager.default.removeItem(at: directory)
        UserDefaults.standard.set(savedSpeed, forKey: "playbackSpeed")
        UserDefaults.standard.set(savedVoice, forKey: "selectedVoice")
    }
}

@MainActor
private final class OfflineTestEngine: SpeechEngine {
    let voices = ["offline-test-\(UUID().uuidString)"]
    private(set) var calls: [String] = []
    func synthesize(_ text: String, voice: String, format: AVAudioFormat) async -> SentenceAudio? {
        calls.append(text)
        return Self.audio()
    }
    static func audio() -> SentenceAudio {
        let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
        buffer.frameLength = 4_800
        for index in 0..<4_800 { buffer.floatChannelData![0][index] = Float(sin(Double(index) * 0.08)) * 0.05 }
        return SentenceAudio(buffer: buffer, tokens: [WordTiming(text: "test", start: 0, end: 0.2)])
    }
}

@MainActor
private final class OfflineTestPlayer: AudioBufferPlayer {
    private(set) var isPlaying = false
    private var completions: [() -> Void] = []
    var count: Int { completions.count }
    func schedule(_ buffer: AVAudioPCMBuffer, onComplete: @escaping () -> Void) { completions.append(onComplete) }
    func play() { isPlaying = true }
    func pause() { isPlaying = false }
    func stop() { isPlaying = false; completions = [] }
    func completeNext() { if !completions.isEmpty { completions.removeFirst()() } }
}
