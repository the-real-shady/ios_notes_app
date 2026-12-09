import SwiftUI
import UIKit

struct PagePhotoViewer: View {
    let image: UIImage
    let page: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZoomablePagePhoto(image: image)
                .background(.black)
                .accessibilityLabel("Фото страницы \(page)")
                .navigationTitle("Страница \(page)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { dismiss() }
                    }
                }
        }
        .environment(\.colorScheme, .dark)
    }
}

private struct ZoomablePagePhoto: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> PhotoScrollView {
        PhotoScrollView(image: image)
    }

    func updateUIView(_ view: PhotoScrollView, context: Context) {}
}

private final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
    private let photo: UIImageView
    private var fittedBounds = CGSize.zero

    init(image: UIImage) {
        photo = UIImageView(image: image)
        super.init(frame: .zero)
        backgroundColor = .black
        photo.contentMode = .scaleAspectFit
        addSubview(photo)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        contentInsetAdjustmentBehavior = .never

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let image = photo.image else { return }
        if fittedBounds != bounds.size {
            fittedBounds = bounds.size
            setZoomScale(1, animated: false)
            let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
            photo.frame = CGRect(origin: .zero,
                                 size: CGSize(width: image.size.width * scale, height: image.size.height * scale))
            contentSize = photo.frame.size
        }
        centerPhoto()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPhoto() }

    private func centerPhoto() {
        let horizontal = max(0, (bounds.width - contentSize.width) / 2)
        let vertical = max(0, (bounds.height - contentSize.height) / 2)
        let insets = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        if contentInset != insets { contentInset = insets }
    }

    @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        let point = gesture.location(in: photo)
        let scale = min(3, maximumZoomScale)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                        width: size.width, height: size.height), animated: true)
    }
}
