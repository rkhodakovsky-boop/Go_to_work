import SwiftUI

struct ChildTaskRow: View {
    let childTask: ChildTask
    let onTap: () -> Void
    let onPhotoTap: (Int) -> Void
    let onDelete: () -> Void
    
    @State private var displayPhotos: [UIImage] = []
    @State private var isLoadingPhotos = false
    @State private var showGallery = false
    @State private var selectedPhotoIndex = 0
    
    private let cacheService = PhotoCacheService.shared
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Date at top
            Text(formatDate(childTask.createdAt))
                .font(.caption)
                .foregroundColor(.secondary)
            
            // Summary
            Text(childTask.summary)
                .font(.headline)
                .foregroundColor(.primary)
            
            // Findings
            if !childTask.findings.isEmpty {
                Text(childTask.findings)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            // Parts
            if !childTask.parts.isEmpty {
                Text(childTask.parts)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            // Photo loading indicator
            if isLoadingPhotos {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Loading photos...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 4)
            }
            
            // Photo thumbnails - ONLY if photos exist and loaded
            if !displayPhotos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(displayPhotos.enumerated()), id: \.offset) { index, photo in
                            Button {
                                selectedPhotoIndex = index
                                showGallery = true
                            } label: {
                                Image(uiImage: photo)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 80, height: 80)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
                .frame(height: 80)
            }
            
            HStack {
                Spacer()
                
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                        .font(.body)
                }
                .buttonStyle(BorderlessButtonStyle())
            }
        }
        .padding()
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .cornerRadius(12)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .task {
            await loadPhotos()
        }
        .onChange(of: childTask.id) { _, _ in
            // Reload photos when childTask changes
            _Concurrency.Task {
                displayPhotos = [] // Clear old photos
                await loadPhotos()
            }
        }
        .onChange(of: childTask.photoURLs) { _, newURLs in
            // Reload photos when photoURLs change (new photos added/removed)
            _Concurrency.Task {
                displayPhotos = [] // Clear old photos
                await loadPhotos()
            }
        }
        .onChange(of: childTask.cachedPhotoBase64?.count ?? 0) { _, _ in
            // Reload photos when cached photos count changes
            _Concurrency.Task {
                displayPhotos = [] // Clear old photos
                await loadPhotos()
            }
        }
        .fullScreenCover(isPresented: $showGallery) {
            FullScreenPhotoGallery(photos: displayPhotos, currentIndex: selectedPhotoIndex)
        }
    }
    
    private func loadPhotos() async {
        print("🔄 ChildTaskRow loading photos for task: \(childTask.id)")
        
        // First, try to use cached Base64 from the model
        if let cached = childTask.cachedPhotoBase64, !cached.isEmpty {
            let images = cached.compactMap { base64 -> UIImage? in
                guard let data = Data(base64Encoded: base64) else { return nil }
                return UIImage(data: data)
            }
            await MainActor.run {
                displayPhotos = images
                print("✅ Loaded \(displayPhotos.count) photos from cachedPhotoBase64")
            }
            return
        }
        
        // If no cached photos in model but we have URLs, download and cache them
        guard !childTask.photoURLs.isEmpty else { 
            await MainActor.run {
                displayPhotos = []
            }
            return 
        }
        
        await MainActor.run {
            isLoadingPhotos = true
        }
        
        // Check local cache first
        let cached = cacheService.getCachedPhotos(for: childTask.id, urls: childTask.photoURLs)
        
        if cached.count == childTask.photoURLs.count {
            // All photos are cached locally
            let images = cached.compactMap { base64 -> UIImage? in
                guard let data = Data(base64Encoded: base64) else { return nil }
                return UIImage(data: data)
            }
            await MainActor.run {
                displayPhotos = images
                isLoadingPhotos = false
                print("✅ Loaded \(displayPhotos.count) photos from local cache")
            }
        } else {
            // Download and cache missing photos
            let base64Array = await cacheService.cachePhotos(urls: childTask.photoURLs, for: childTask.id)
            
            let images = base64Array.compactMap { base64 -> UIImage? in
                guard let data = Data(base64Encoded: base64) else { return nil }
                return UIImage(data: data)
            }
            
            await MainActor.run {
                displayPhotos = images
                isLoadingPhotos = false
                print("✅ Downloaded and cached \(displayPhotos.count) photos")
            }
        }
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
