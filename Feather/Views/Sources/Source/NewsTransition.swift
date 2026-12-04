//
//  NewsTransition.swift
//  Feather
//
//  Created by samsam on 11/30/26.
//

import UIKit

internal final class NewsTransition: NSObject, UIViewControllerTransitioningDelegate {
	internal static let cardCornerRadius: CGFloat = 20
	
	internal weak var sourceView: UIView?
	internal var snapshot: UIView?
	
	internal init(sourceView: UIView?) {
		self.sourceView = sourceView
	}
	
	internal func presentationController(
		forPresented presented: UIViewController,
		presenting: UIViewController?,
		source: UIViewController
	) -> UIPresentationController? {
		NewsPresentationController(presentedViewController: presented, presenting: presenting)
	}
	
	internal func animationController(
		forPresented presented: UIViewController,
		presenting: UIViewController,
		source: UIViewController
	) -> UIViewControllerAnimatedTransitioning? {
		NewsAnimator(transition: self, isPresenting: true)
	}
	
	internal func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
		NewsAnimator(transition: self, isPresenting: false)
	}
	
	fileprivate func sourceFrame(in containerView: UIView) -> CGRect? {
		guard let sourceView, sourceView.window != nil else {
			return nil
		}
		
		return containerView.convert(sourceView.bounds, from: sourceView)
	}
	
	fileprivate func makeSourceSnapshot() -> UIView? {
		let viewToSnapshot = (sourceView as? UICollectionViewCell)?.contentView ?? sourceView
		return viewToSnapshot?.snapshotView(afterScreenUpdates: false)
	}
}

// MARK: - Presentation

private final class NewsPresentationController: UIPresentationController {
	private let dimmingView: UIView = {
		let view = UIView()
		view.backgroundColor = UIColor.black.withAlphaComponent(0.5)
		view.alpha = 0
		return view
	}()
	
	private var scrollView: UIScrollView? {
		presentedView?.subviews.compactMap { $0 as? UIScrollView }.first
	}
	
	internal override var frameOfPresentedViewInContainerView: CGRect {
		guard let containerView else {
			return .zero
		}
		
		let available = containerView.bounds.inset(by: containerView.safeAreaInsets).insetBy(dx: 12, dy: 12)
		let size = CGSize(width: min(available.width, 640), height: min(available.height, 560))
		
		return CGRect(
			x: available.midX - size.width / 2,
			y: available.midY - size.height / 2,
			width: size.width,
			height: size.height
		)
	}
	
	internal override func presentationTransitionWillBegin() {
		guard let containerView else {
			return
		}
		
		dimmingView.frame = containerView.bounds
		dimmingView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		dimmingView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissPresented)))
		containerView.insertSubview(dimmingView, at: 0)
		
		let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
		panGesture.delegate = self
		presentedView?.addGestureRecognizer(panGesture)
		
		presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
			self.dimmingView.alpha = 1
		})
	}
	
	internal override func dismissalTransitionWillBegin() {
		presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
			self.dimmingView.alpha = 0
		})
	}
	
	internal override func containerViewDidLayoutSubviews() {
		super.containerViewDidLayoutSubviews()
		
		if 
			presentedViewController.transitionCoordinator == nil, 
			presentedView?.transform == .identity 
		{
			presentedView?.frame = frameOfPresentedViewInContainerView
		}
	}
	
	@objc private func dismissPresented() {
		presentedViewController.dismiss(animated: true)
	}
	
	@objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
		guard 
			let presentedView, 
			let containerView 
		else {
			return
		}
		
		let translation = gesture.translation(in: containerView)
		let velocity = gesture.velocity(in: containerView)
		let progress = min(max(translation.y / 400, 0), 1)
		
		switch gesture.state {
		case .changed:
			if let scrollView, scrollView.contentOffset.y < 0 {
				scrollView.contentOffset.y = 0
			}
			
			presentedView.transform = CGAffineTransform(translationX: translation.x, y: max(translation.y, 0))
			dimmingView.alpha = 1 - progress
		case .ended where translation.y > 140 || velocity.y > 1000:
			presentedViewController.dismiss(animated: true)
		case .ended, .cancelled:
			UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: []) {
				presentedView.transform = .identity
				self.dimmingView.alpha = 1
			}
		default:
			break
		}
	}
}

extension NewsPresentationController: UIGestureRecognizerDelegate {
	internal func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
		guard let panGesture = gestureRecognizer as? UIPanGestureRecognizer else {
			return true
		}
		
		let velocity = panGesture.velocity(in: containerView)
		return presentedViewController.transitionCoordinator == nil
		&& (scrollView?.contentOffset.y ?? 0) <= 0
		&& velocity.y > abs(velocity.x)
	}
	
	internal func gestureRecognizer(
		_ gestureRecognizer: UIGestureRecognizer,
		shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
	) -> Bool {
		true
	}
}

// MARK: - Animation

private final class NewsAnimator: NSObject, UIViewControllerAnimatedTransitioning {
	private static let sourceCornerRadius: CGFloat = 20
	private static let presentDuration: TimeInterval = 0.5
	private static let dismissMoveDuration: TimeInterval = 0.4
	private static let dismissFadeDuration: TimeInterval = 0.075
	
	private let transition: NewsTransition
	private let isPresenting: Bool
	
	internal init(transition: NewsTransition, isPresenting: Bool) {
		self.transition = transition
		self.isPresenting = isPresenting
	}
	
	internal func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
		isPresenting ? Self.presentDuration : Self.dismissMoveDuration + Self.dismissFadeDuration
	}
	
	internal func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
		if isPresenting {
			present(using: transitionContext)
		} else {
			dismiss(using: transitionContext)
		}
	}
	
	private func present(using context: UIViewControllerContextTransitioning) {
		guard
			let toViewController = context.viewController(forKey: .to),
			let toView = context.view(forKey: .to)
		else {
			context.completeTransition(false)
			return
		}
		
		let containerView = context.containerView
		let finalFrame = context.finalFrame(for: toViewController)
		let startFrame = transition.sourceFrame(in: containerView)
		
		containerView.addSubview(toView)
		toView.frame = startFrame ?? finalFrame
		toView.alpha = startFrame == nil ? 0 : 1
		toView.layer.cornerRadius = Self.sourceCornerRadius
		
		let cardSnapshot = transition.makeSourceSnapshot()
		var cardSnapshotEndFrame = CGRect.zero
		
		if let cardSnapshot {
			cardSnapshot.frame = toView.bounds
			cardSnapshotEndFrame = CGRect(
				x: 0,
				y: 0,
				width: finalFrame.width,
				height: finalFrame.width * cardSnapshot.bounds.height / cardSnapshot.bounds.width
			)
			toView.addSubview(cardSnapshot)
			transition.snapshot = cardSnapshot
		}
		
		transition.sourceView?.isHidden = true
		
		UIView.animate(
			withDuration: Self.presentDuration,
			delay: 0,
			usingSpringWithDamping: 0.85,
			initialSpringVelocity: 0,
			options: [],
			animations: {
				toView.frame = finalFrame
				toView.alpha = 1
				toView.layer.cornerRadius = NewsTransition.cardCornerRadius
				cardSnapshot?.frame = cardSnapshotEndFrame
			},
			completion: { _ in
				cardSnapshot?.removeFromSuperview()
				context.completeTransition(!context.transitionWasCancelled)
			}
		)
		
		UIView.animate(withDuration: Self.presentDuration * 0.4, delay: 0, options: .curveEaseInOut) {
			cardSnapshot?.alpha = 0
		}
	}
	
	private func dismiss(using context: UIViewControllerContextTransitioning) {
		guard let fromView = context.view(forKey: .from) else {
			context.completeTransition(false)
			return
		}
		
		let containerView = context.containerView
		let endFrame = transition.sourceFrame(in: containerView)
		
		let draggedFrame = fromView.frame
		fromView.transform = .identity
		fromView.frame = draggedFrame
		
		if let contentSnapshot = fromView.snapshotView(afterScreenUpdates: false) {
			contentSnapshot.frame = fromView.bounds
			fromView.addSubview(contentSnapshot)
		}
		
		let cardSnapshot = endFrame == nil 
		? nil 
		: transition.snapshot
		
		if 
			let endFrame, 
			let cardSnapshot 
		{
			cardSnapshot.alpha = 0
			cardSnapshot.frame = CGRect(
				x: draggedFrame.minX,
				y: draggedFrame.minY,
				width: draggedFrame.width,
				height: draggedFrame.width * endFrame.height / endFrame.width
			)
			containerView.insertSubview(cardSnapshot, belowSubview: fromView)
		}
		
		UIView.animate(
			withDuration: Self.dismissMoveDuration * 0.15, 
			delay: 0, 
			options: .curveEaseIn
		) {
			cardSnapshot?.alpha = 1
		}
		
		UIView.animate(
			withDuration: Self.dismissMoveDuration,
			delay: 0,
			usingSpringWithDamping: 1,
			initialSpringVelocity: 0,
			options: [],
			animations: {
				if let endFrame {
					fromView.frame = endFrame
					fromView.layer.cornerRadius = Self.sourceCornerRadius
					cardSnapshot?.frame = endFrame
				}
			},
			completion: { _ in
				fromView.removeFromSuperview()
				
				guard let cardSnapshot else {
					context.completeTransition(!context.transitionWasCancelled)
					return
				}
				
				cardSnapshot.removeFromSuperview()
				self.transition.sourceView?.isHidden = false
				context.completeTransition(!context.transitionWasCancelled)
			}
		)
		
		UIView.animate(withDuration: Self.dismissMoveDuration * 0.75, delay: 0, options: .curveEaseInOut) {
			fromView.alpha = 0
		}
	}
}
