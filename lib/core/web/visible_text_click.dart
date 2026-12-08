/// Builds a bounded page expression that clicks one uniquely named visible
/// link, button, menu item, tab or native disclosure without exposing attributes.
library;

import 'dart:convert';

import 'cdp_visible_documents.dart';

String visibleTextClickScript(String label) =>
    ('''(() => {
  $cdpVisibleTextJs
''' r'''
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const candidates = document.querySelectorAll('a,button,[role="button"],[role="link"],[role="menuitem"],' + tabSelector + ',' + detailsSummarySelector);
  const matches = [];
  let inspected = 0;
  for (const element of candidates) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!visible(element)) continue;
    // A read probe can truncate its output; an action must match the full label.
    const text = (renderedText(element, Infinity) || element.getAttribute('aria-label') || element.getAttribute('title') || '').replace(/\s+/g, ' ').trim();
    if (text === expected) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  if (declaredDisabled(matches[0])) return {ok:false,error:'not_found'};
  matches[0].click();
  return {ok:true};
})()''')
        .replaceFirst('@@LABEL@@', jsonEncode(label));

/// Builds a bounded expression that fills one uniquely labelled visible text
/// or temporal field. It never reads or returns the target field's value.
String visibleTextFillScript(String label, String value) =>
    r'''(() => {
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const nextValue = @@VALUE@@;
  if (nextValue.length > 10000) return {ok:false,error:'value_too_long'};
  const temporalTypes = ['date','datetime-local','month','week','time'];
  const inputTypes = ['text','search','email','url','tel','number', ...temporalTypes];
  const fields = document.querySelectorAll('input,textarea');
  const matches = [];
  let inspected = 0;
  for (const element of fields) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!element.isConnected) continue;
    const style = getComputedStyle(element);
    if (style.display === 'none' || style.visibility === 'hidden' || style.visibility === 'collapse' || Number(style.opacity) === 0 || element.getClientRects().length === 0) continue;
    if (element.matches(':disabled') || element.readOnly || element.closest('[hidden],[inert],[aria-hidden="true"]')) continue;
    if (element.tagName === 'INPUT' && !inputTypes.includes(element.type)) continue;
    const labels = [];
    if (element.labels) for (const item of element.labels) labels.push(item.innerText || item.textContent || '');
    labels.push(element.getAttribute('aria-label') || '', element.getAttribute('placeholder') || '', element.getAttribute('title') || '');
    if (labels.some(text => text.replace(/\s+/g, ' ').trim() === expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const field = matches[0];
  const prototype = field.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
  const valueProperty = Object.getOwnPropertyDescriptor(prototype, 'value');
  if (nextValue !== '' && field.tagName === 'INPUT' && temporalTypes.includes(field.type)) {
    // Let the browser validate the syntax without touching the actual field.
    const probe = document.createElement('input');
    probe.type = field.type;
    valueProperty.set.call(probe, nextValue);
    if (valueProperty.get.call(probe) === '') return {ok:false,error:'invalid_value'};
  }
  valueProperty.set.call(field, nextValue);
  field.dispatchEvent(new Event('input', {bubbles:true}));
  field.dispatchEvent(new Event('change', {bubbles:true}));
  return {ok:true};
})()'''
        .replaceAllMapped(RegExp(r'@@(?:LABEL|VALUE)@@'), (token) {
          return jsonEncode(token[0] == '@@LABEL@@' ? label : value);
        });

/// Builds a bounded expression that selects one uniquely labelled visible
/// option in a single-select control without exposing option values.
String visibleTextSelectOptionScript(String label, String optionLabel) =>
    r'''(() => {
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const wanted = @@OPTION@@.replace(/\s+/g, ' ').trim();
  const controls = document.querySelectorAll('select');
  const matches = [];
  let inspected = 0;
  for (const element of controls) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!element.isConnected) continue;
    const style = getComputedStyle(element);
    if (style.display === 'none' || style.visibility === 'hidden' || style.visibility === 'collapse' || Number(style.opacity) === 0 || element.getClientRects().length === 0) continue;
    if (element.disabled || element.multiple || element.closest('[hidden],[inert],[aria-hidden="true"]')) continue;
    const labels = [];
    if (element.labels) for (const item of element.labels) labels.push(item.innerText || item.textContent || '');
    labels.push(element.getAttribute('aria-label') || '', element.getAttribute('title') || '');
    if (labels.some(text => text.replace(/\s+/g, ' ').trim() === expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const control = matches[0];
  const options = Array.from(control.options).filter(option => !option.disabled && option.textContent.replace(/\s+/g, ' ').trim() === wanted);
  if (options.length === 0) return {ok:false,error:'option_not_found'};
  if (options.length > 1) return {ok:false,error:'option_ambiguous'};
  const option = options[0];
  const setter = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set;
  setter.call(control, option.value);
  control.dispatchEvent(new Event('input', {bubbles:true}));
  control.dispatchEvent(new Event('change', {bubbles:true}));
  return {ok:true};
})()'''
        .replaceFirst('@@LABEL@@', jsonEncode(label))
        .replaceFirst('@@OPTION@@', jsonEncode(optionLabel));

/// Builds a bounded expression that replaces the selection of one uniquely
/// labelled visible native multi-select without exposing option values.
String visibleTextSelectOptionsScript(String label, List<String> optionLabels) =>
    r'''(() => {
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const wanted = @@OPTIONS@@.map(text => text.replace(/\s+/g, ' ').trim());
  if (wanted.length > 200 || new Set(wanted).size !== wanted.length) return {ok:false,error:'invalid_options'};
  const controls = document.querySelectorAll('select[multiple]');
  const matches = [];
  let inspected = 0;
  for (const element of controls) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!element.isConnected) continue;
    const style = getComputedStyle(element);
    if (style.display === 'none' || style.visibility === 'hidden' || style.visibility === 'collapse' || Number(style.opacity) === 0 || element.getClientRects().length === 0) continue;
    if (element.disabled || element.closest('[hidden],[inert],[aria-hidden="true"]')) continue;
    const labels = [];
    if (element.labels) for (const item of element.labels) labels.push(item.innerText || item.textContent || '');
    labels.push(element.getAttribute('aria-label') || '', element.getAttribute('title') || '');
    if (labels.some(text => text.replace(/\s+/g, ' ').trim() === expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const control = matches[0];
  const options = Array.from(control.options);
  const selected = [];
  for (const label of wanted) {
    const found = options.filter(option => !option.disabled && option.textContent.replace(/\s+/g, ' ').trim() === label);
    if (found.length === 0) return {ok:false,error:'option_not_found'};
    if (found.length > 1) return {ok:false,error:'option_ambiguous'};
    selected.push(found[0]);
  }
  if (selected.length === 0 && control.required) return {ok:false,error:'selection_required'};
  const setter = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set;
  const selectedSet = new Set(selected);
  let changed = false;
  for (const option of options) {
    const next = selectedSet.has(option);
    if (option.selected !== next) { option.selected = next; changed = true; }
  }
  if (changed) {
    control.dispatchEvent(new Event('input', {bubbles:true}));
    control.dispatchEvent(new Event('change', {bubbles:true}));
  }
  return {ok:true};
})()'''
        .replaceFirst('@@LABEL@@', jsonEncode(label))
        .replaceFirst('@@OPTIONS@@', jsonEncode(optionLabels));

/// Builds a bounded expression that sets one uniquely labelled visible native
/// checkbox to an explicit state without returning its current or new state.
String visibleTextSetCheckboxScript(String label, bool checked) =>
    r'''(() => {
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const wanted = @@CHECKED@@;
  const controls = document.querySelectorAll('input[type="checkbox"]');
  const matches = [];
  let inspected = 0;
  for (const element of controls) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!element.isConnected) continue;
    const style = getComputedStyle(element);
    if (style.display === 'none' || style.visibility === 'hidden' || style.visibility === 'collapse' || Number(style.opacity) === 0 || element.getClientRects().length === 0) continue;
    if (element.disabled || element.closest('[hidden],[inert],[aria-hidden="true"]')) continue;
    const labels = [];
    if (element.labels) for (const item of element.labels) labels.push(item.innerText || item.textContent || '');
    labels.push(element.getAttribute('aria-label') || '', element.getAttribute('title') || '');
    if (labels.some(text => text.replace(/\s+/g, ' ').trim() === expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const checkbox = matches[0];
  if (checkbox.checked !== wanted) {
    checkbox.checked = wanted;
    checkbox.dispatchEvent(new Event('input', {bubbles:true}));
    checkbox.dispatchEvent(new Event('change', {bubbles:true}));
  }
  return {ok:true};
})()'''
        .replaceFirst('@@LABEL@@', jsonEncode(label))
        .replaceFirst('@@CHECKED@@', jsonEncode(checked));

/// Builds a bounded expression that selects one uniquely labelled visible
/// native radio button without returning its current or new state.
String visibleTextSelectRadioScript(String label) =>
    r'''(() => {
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const controls = document.querySelectorAll('input[type="radio"]');
  const matches = [];
  let inspected = 0;
  for (const element of controls) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!element.isConnected) continue;
    const style = getComputedStyle(element);
    if (style.display === 'none' || style.visibility === 'hidden' || style.visibility === 'collapse' || Number(style.opacity) === 0 || element.getClientRects().length === 0) continue;
    if (element.disabled || element.closest('[hidden],[inert],[aria-hidden="true"]')) continue;
    const labels = [];
    if (element.labels) for (const item of element.labels) labels.push(item.innerText || item.textContent || '');
    labels.push(element.getAttribute('aria-label') || '', element.getAttribute('title') || '');
    if (labels.some(text => text.replace(/\s+/g, ' ').trim() === expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const radio = matches[0];
  if (!radio.checked) {
    radio.click();
  }
  return {ok:true};
})()'''
        .replaceFirst('@@LABEL@@', jsonEncode(label));
