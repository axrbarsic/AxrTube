// Короткое касание — удар, движение вбок — другой эффект.
export function swipes(target, { tap, turn }) {
    let start = null;
    target.addEventListener('pointerdown', event => { start = { x: event.clientX, y: event.clientY }; target.setPointerCapture(event.pointerId); });
    target.addEventListener('pointercancel', () => { start = null; });
    target.addEventListener('pointerup', event => {
        if (!start) return;
        const x = event.clientX - start.x, y = event.clientY - start.y;
        start = null;
        if (Math.abs(x) > 45 && Math.abs(x) > Math.abs(y) * 1.3) turn(x < 0 ? 1 : -1);
        else if (Math.hypot(x, y) < 12) tap();
    });
}
