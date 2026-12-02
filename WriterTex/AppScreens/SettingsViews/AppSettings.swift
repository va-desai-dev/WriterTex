//
//  AppSettings.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/5/26.
//

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// The name and avatar new comments, replies and tracked changes are signed with.
struct AuthorSettingsField: View {
    @AppStorage(DefaultKey<String>.userName.rawValue) private var userName: String = ""
    @AppStorage(DefaultKey<Data>.userAvatar.rawValue) private var userAvatarData: Data = Data()

    var body: some View {
        Section {
            HStack(spacing: 12) {
                AuthorAvatarPickerButton(avatarData: $userAvatarData)
                TextField("Author Name", text: $userName, prompt: Text(verbatim: commentAuthorName(ignoringCustomName: true)))
                    .labelsHidden()
            }
        } header: {
            Text("Authoring Name and Avatar")
        } footer: {
            Text("Your name and avatar are kept on this Mac and saved into the comments and tracked changes you make, so people you share a document with can see who wrote them. Changing them doesn’t alter what you’ve already written. Learn more in our [Privacy Policy](https://vdesai.xyz/writer-tex/).")
                .foregroundStyle(.secondary)
        }
    }
}

/// A round author avatar, or a generic person glyph when there's none.
///
/// `imageData` is the avatar saved with a comment. Comments written before
/// avatars were saved with them carry none; when `author` is you, your current
/// avatar from Settings stands in, and follows it as it changes.
struct AuthorAvatarView: View {
    var imageData: Data?
    var author: String? = nil
    var size: CGFloat = 24

    @AppStorage(DefaultKey<Data>.userAvatar.rawValue) private var ownAvatar: Data = Data()
    @AppStorage(DefaultKey<String>.userName.rawValue) private var ownName: String = ""

    private var shownData: Data? {
        Self.shownAvatar(saved: imageData, author: author, ownAvatar: ownAvatar, ownName: ownName)
    }

    /// The saved avatar, else yours when `author` is you (by your Settings
    /// name or account name), else none.
    static func shownAvatar(saved: Data?, author: String?, ownAvatar: Data, ownName: String) -> Data? {
        if let saved, !saved.isEmpty { return saved }
        guard let author, !ownAvatar.isEmpty else { return nil }
        let trimmed = ownName.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = [trimmed, commentAuthorName(ignoringCustomName: true)].filter { !$0.isEmpty }
        return names.contains(author) ? ownAvatar : nil
    }

    var body: some View {
        if let data = shownData, let nsImage = NSImage(data: data) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityHidden(true)
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}

/// An image waiting to be cropped. A wrapper rather than a retroactive
/// `Identifiable` conformance on `NSImage`, which AppKit could one day add itself.
struct AvatarCropRequest: Identifiable {
    let id = UUID()
    let image: NSImage
}

struct AuthorAvatarPickerButton: View {
    @Binding var avatarData: Data
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var cropRequest: AvatarCropRequest?
    @State private var showsPhotoPicker = false
    @State private var showsFileImporter = false

    var body: some View {
        Menu {
            Button("Choose from Photos…") { showsPhotoPicker = true }
            Button("Choose from Files…") { showsFileImporter = true }
            if !avatarData.isEmpty, let currentImage = NSImage(data: avatarData) {
                Button("Edit Crop & Zoom…") {
                    cropRequest = AvatarCropRequest(image: currentImage)
                }
                Divider()
                Button("Remove Avatar", role: .destructive) {
                    avatarData = Data()
                }
            }
        } label: {
            AuthorAvatarView(imageData: avatarData, size: 36)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose, crop or remove your avatar")
        .accessibilityLabel("Author Avatar")
        .photosPicker(isPresented: $showsPhotoPicker, selection: $selectedPhoto, matching: .images)
        .task(id: selectedPhoto) {
            guard let item = selectedPhoto else { return }
            selectedPhoto = nil
            if let data = try? await item.loadTransferable(type: Data.self), let image = NSImage(data: data) {
                cropRequest = AvatarCropRequest(image: image)
            }
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let image = NSImage(contentsOf: url) {
                cropRequest = AvatarCropRequest(image: image)
            }
        }
        .sheet(item: $cropRequest) { request in
            AvatarCircularCropSheet(image: request.image) { croppedData in
                avatarData = croppedData
                cropRequest = nil
            } onCancel: {
                cropRequest = nil
            }
        }
    }
}

struct AvatarCircularCropSheet: View {
    let image: NSImage
    let onSave: (Data) -> Void
    let onCancel: () -> Void

    @State private var zoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize = .zero

    private let cropSize: CGFloat = 220
    /// Saved avatars are this many pixels square: crisp at the sizes they're
    /// shown, and small enough to ride along in every comment a document saves.
    static let savedPixels: CGFloat = 128

    var body: some View {
        VStack(spacing: 16) {
            Text("Move and Scale")
                .font(.headline)

            ZStack {
                Color.black.opacity(0.85)

                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: cropSize * zoom, height: cropSize * zoom)
                    .offset(offset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                offset = clamped(CGSize(
                                    width: dragStart.width + value.translation.width,
                                    height: dragStart.height + value.translation.height
                                ))
                            }
                            .onEnded { _ in
                                dragStart = offset
                            }
                    )
                Circle()
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: cropSize, height: cropSize)
                    .allowsHitTesting(false)
            }
            .frame(width: cropSize + 40, height: cropSize + 40)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 10) {
                Image(systemName: "photo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $zoom, in: 1.0...4.0)
                    .accessibilityLabel("Zoom")
                Image(systemName: "photo")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .frame(width: cropSize)
            // Zooming out pulls the image back over the circle.
            .onChange(of: zoom) {
                offset = clamped(offset)
                dragStart = offset
            }

            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Set Avatar") {
                    if let data = Self.croppedAvatar(image, zoom: zoom, offset: offset, cropSize: cropSize) {
                        onSave(data)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 320)
    }

    /// Keeps the image covering the whole circle, so no empty corner is saved.
    /// Keeps the image covering the whole circle. A tall or wide image fills
    /// the square by its short side and overflows along its long one, so it
    /// can be panned that way even unzoomed: a portrait's face is often near
    /// the top.
    private func clamped(_ proposed: CGSize) -> CGSize {
        let shown = Self.filledSize(of: image.size, side: cropSize * zoom)
        let limitX = max(0, (shown.width - cropSize) / 2)
        let limitY = max(0, (shown.height - cropSize) / 2)
        return CGSize(width: min(max(proposed.width, -limitX), limitX),
                      height: min(max(proposed.height, -limitY), limitY))
    }

    /// The size `scaledToFill` draws an image of `size` at in a `side` square.
    static func filledSize(of size: NSSize, side: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: side, height: side) }
        let scale = side / min(size.width, size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// The part of `image` inside the crop circle, as a `savedPixels`-square JPEG.
    @MainActor
    static func croppedAvatar(_ image: NSImage, zoom: CGFloat, offset: CGSize, cropSize: CGFloat) -> Data? {
        let content = Image(nsImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: cropSize * zoom, height: cropSize * zoom)
            .offset(offset)
            .frame(width: cropSize, height: cropSize)
            .clipped()
            // A transparent image would turn black as a JPEG.
            .background(Color.white)

        let renderer = ImageRenderer(content: content)
        renderer.scale = savedPixels / cropSize
        guard let cgImage = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cgImage)
            .representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }
}
