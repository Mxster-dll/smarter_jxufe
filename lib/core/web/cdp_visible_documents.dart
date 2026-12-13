const cdpVisibleChildDocumentLimit = 10;

/// Shared visibility, disabled-state and text rules for browser reads and actions.
const cdpVisibleTextJs = r'''
  const concealed = '[hidden],[inert],[aria-hidden="true"]';
  const detailsSummarySelector = 'details > summary:first-of-type';
  const tabSelector = '[role="tab"]';
  const visible = e => {
    if (!e.getClientRects().length || e.closest(concealed)) return false;
    let child = null;
    for (let n = e; n; n = n.parentElement) {
      // Chromium can retain layout boxes for descendants of closed details.
      if (child && n.localName === 'details' && !n.open && !child.matches(detailsSummarySelector)) return false;
      const s = n.ownerDocument.defaultView.getComputedStyle(n);
      if (s.display === 'none' || s.visibility !== 'visible' || s.opacity === '0') return false;
      child = n;
    }
    return true;
  };
  // A fieldset may disable native descendants without setting their .disabled
  // property. ARIA exposes disabled semantics but need not block browser events.
  const declaredDisabled = e => e.matches(':disabled') ||
    e.closest('[aria-disabled="true" i]') !== null;
  // Keep editable and hidden descendants out of generic text channels.
  const protectedText = concealed + ',[contenteditable],textarea,select,script,style,noscript';
  const renderedText = (root, limit) => {
    if (!root || root.isContentEditable || root.closest(protectedText) || !visible(root)) return '';
    if (!root.querySelector(protectedText)) return (root.innerText || '').trim();
    const walker = root.ownerDocument.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
      acceptNode: n => {
        if (n.nodeType === Node.TEXT_NODE) return visible(n.parentElement) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP;
        return n.matches(protectedText) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP;
      }
    });
    let text = '';
    for (let n; text.length <= limit && (n = walker.nextNode());) {
      const part = n.data.trim();
      if (part) text += (text ? '\n' : '') + part.slice(0, limit + 1 - text.length);
    }
    return text;
  };
  const normalized = text => (text || '').trim().replace(/\s+/g, ' ');
  const visibleLabel = (e, limit) => normalized(renderedText(e, limit)) ||
    normalized(e.getAttribute('aria-label')) || normalized(e.getAttribute('title'));
  const fieldLabels = (e, limit) => [
    ...Array.from(e.labels || [], item => normalized(renderedText(item, limit))),
    normalized(e.getAttribute('aria-label')), normalized(e.getAttribute('title'))
  ].filter(Boolean);
''';

/// Native dropdown entries do not have layout boxes when the popup is closed.
/// Use their displayed labels, never their submission values.
const cdpSelectJs = r'''
  const optionLabel = option => normalized(option.label || option.textContent);
  const listedOption = option => {
    if (option.closest(concealed)) return false;
    for (let n = option; n && n.localName !== 'select'; n = n.parentElement) {
      const style = n.ownerDocument.defaultView.getComputedStyle(n);
      if (style.display === 'none' || style.visibility !== 'visible' || style.opacity === '0') return false;
    }
    return true;
  };
''';

/// Shared JavaScript helpers for isolated, read-only document probes.
const cdpVisibleDocumentsJs = '$cdpVisibleTextJs' r'''
  const tabSelectionState = e => {
    const selected = e.getAttribute('aria-selected');
    return selected === 'true' ? true : selected === 'false' ? false : null;
  };
  const disclosureState = e => {
    if (e.matches(detailsSummarySelector)) return e.parentElement.open;
    const expanded = e.getAttribute('aria-expanded');
    return expanded === 'true' ? true : expanded === 'false' ? false : null;
  };
  const childDocument = frame => {
    if (!visible(frame)) return null;
    const rect = frame.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return null;
    // A cross-origin or sandboxed opaque frame has no accessible document.
    const doc = frame.contentDocument;
    if (!doc?.body || !doc.defaultView) return null;
    const url = new URL(doc.URL);
    if (!['http:', 'https:'].includes(url.protocol) || url.origin !== location.origin ||
        doc.defaultView.origin !== location.origin) return null;
    const authPath = /(?:^|\/)(?:amp-auth-adapter|auth|cas|oauth2?|sso|login|signin|passport)(?:\/|\.|$)/i;
    if (authPath.test(decodeURIComponent(url.pathname)) || doc.querySelector('input[type="password" i]')) return null;
    return doc;
  };
  const inspectChildDocuments = (visit, limit) => {
    let scanned = 0;
    const documents = [document];
    for (const doc of documents) {
      for (const frame of doc.querySelectorAll('iframe,frame')) {
        if (++scanned > 100) return true;
        let child;
        try { child = childDocument(frame); } catch (_) { continue; }
        if (!child) continue;
        if (documents.length > limit) return true;
        documents.push(child);
        visit(child);
      }
    }
    return false;
  };
''';
