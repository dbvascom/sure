import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static values = { formId: String, submitterId: String, targetFrame: String };

  submit() {
    const form = document.getElementById(this.formIdValue);
    if (!form) return;

    const submitter = this.hasSubmitterIdValue
      ? document.getElementById(this.submitterIdValue)
      : null;

    if (submitter && this.hasTargetFrameValue) {
      const frame = document.getElementById(this.targetFrameValue);
      if (!frame) return;

      const scrollContainer = frame.closest("main") || document.scrollingElement;
      const scrollTop = scrollContainer?.scrollTop;
      const scrollLeft = scrollContainer?.scrollLeft;
      frame.addEventListener(
        "turbo:frame-load",
        () => this.restoreScrollAfterLayout(scrollContainer, scrollTop, scrollLeft),
        { once: true },
      );

      const url = new URL(submitter.formAction, window.location.href);
      url.search = new URLSearchParams(new FormData(form)).toString();
      const nextSource = url.toString();

      if (frame.src === nextSource) {
        frame.reload();
      } else {
        frame.src = nextSource;
      }
      return;
    }

    form.requestSubmit(submitter || undefined);
  }

  restoreScrollAfterLayout(container, top, left) {
    if (!container || top === undefined || left === undefined) return;

    // The dashboard masonry controller recalculates card spans on the next
    // animation frame. Restore for a few frames so browser scroll anchoring
    // cannot move the internal app viewport during those layout passes.
    let framesRemaining = 3;
    const restore = () => {
      container.scrollTop = top;
      container.scrollLeft = left;
      framesRemaining -= 1;
      if (framesRemaining > 0) requestAnimationFrame(restore);
    };
    requestAnimationFrame(restore);
  }
}
