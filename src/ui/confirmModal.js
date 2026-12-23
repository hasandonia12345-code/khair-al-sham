function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function confirmAction({
  title = 'تأكيد الإجراء',
  message = '',
  confirmText = 'تأكيد',
  cancelText = 'إلغاء',
  danger = true,
} = {}) {
  return new Promise((resolve) => {
    const existing = document.getElementById('app-confirm-backdrop');
    if (existing) existing.remove();

    const backdrop = document.createElement('div');
    backdrop.id = 'app-confirm-backdrop';
    backdrop.className = 'modal-backdrop';
    backdrop.setAttribute('role', 'dialog');
    backdrop.setAttribute('aria-modal', 'true');
    backdrop.setAttribute('aria-labelledby', 'app-confirm-title');

    backdrop.innerHTML = `
      <div class="modal-dialog">
        <div class="modal-icon ${danger ? 'modal-icon-danger' : 'modal-icon-info'}" aria-hidden="true">
          ${danger ? '⚠️' : 'ℹ️'}
        </div>
        <h3 id="app-confirm-title" class="modal-title">${escapeHtml(title)}</h3>
        <div class="modal-message">${escapeHtml(message).replace(/\n/g, '<br>')}</div>
        <div class="modal-actions">
          <button type="button" id="app-confirm-ok" class="btn ${danger ? 'btn-danger-solid' : 'btn-primary'}">${escapeHtml(confirmText)}</button>
          <button type="button" id="app-confirm-cancel" class="btn btn-secondary">${escapeHtml(cancelText)}</button>
        </div>
      </div>
    `;

    function cleanup(result) {
      document.removeEventListener('keydown', onKeyDown);
      backdrop.remove();
      resolve(result);
    }

    function onKeyDown(e) {
      if (e.key === 'Escape') {
        cleanup(false);
      }
    }

    backdrop.addEventListener('click', (e) => {
      if (e.target === backdrop) cleanup(false);
    });

    backdrop.querySelector('#app-confirm-cancel').addEventListener('click', () => cleanup(false));
    backdrop.querySelector('#app-confirm-ok').addEventListener('click', () => cleanup(true));

    document.addEventListener('keydown', onKeyDown);
    document.body.appendChild(backdrop);
  });
}
