import SwiftUI

/// Retains upstream time/AI text and styling; metadata never blocks playback.
struct DYWorkMetadataText: View {
    let item: DYAweme
    let active: Bool
    @State private var recovered: (id: String, city: String?, country: String?)?
    private struct Key: Hashable {
        let id: String; let active: Bool
        let city: String?; let country: String?
    }
    var body: some View {
        let stored = recovered?.id == item.id ? recovered : nil
        // Prepared neighbours and disk-cache hits are available on the first render, not a later task hop.
        let cached = DYPublicationRegionClient.shared.cached(item.id)
        let place = DYPublicationRegion.name(for: item.publicationCityCode, country: item.publicationCountry)
            ?? DYPublicationRegion.name(for: stored?.city, country: stored?.country)
            ?? DYPublicationRegion.name(for: cached?.city, country: cached?.country)
        // Missing web metadata is not a confirmed unknown: show the region once resolved.
        Group {
            if let text = DYPublicationRegion.metadata(item.metadataText(), place: place, resolved: stored != nil || cached != nil) {
                Text(text).accessibilityIdentifier("douyin.video.metadata")
            }
        }
        .task(id: Key(id: item.id, active: active,
                      city: item.publicationCityCode, country: item.publicationCountry)) {
            // 邻页只读缓存不发请求：滑动中三页同时查发布地跟起播抢网络/主线程，
            // 滑成当前页（active 变 true，task id 随之变化）再补查
            guard active, place == nil else { return }
            let result = await DYPublicationRegionClient.shared.lookup(item.id)
            guard !Task.isCancelled else { return }
            recovered = (item.id, result.city, result.country)
        }
    }
}
