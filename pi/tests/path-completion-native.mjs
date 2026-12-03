// Pi's native Editor API requires JavaScript. This complements actual CLI/tmux
// coverage by executing the separately resolved extension-visible Editor asset.
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';
import {mkdtempSync, writeFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
const {Editor, CombinedAutocompleteProvider} = await import(pathToFileURL(process.argv[2]));
const completion = new CombinedAutocompleteProvider([], process.cwd());
for (const key of ['\r', '\t']) {
  for (const cancel of [false, true]) {
    let settle;
    const query = new Promise(resolve => { settle = resolve; });
    const editor = new Editor({requestRender() {}}, {borderColor: s => s, selectList: {}});
    editor.focused = true;
    editor.setAutocompleteProvider({
      getSuggestions: () => query,
      applyCompletion: (...args) => completion.applyCompletion(...args),
    });
    let submitted = 0;
    editor.onSubmit = () => { submitted++; };
    editor.setText('@./epi');
    const item = {value:'@./epistemics.md', label:'epistemics.md'};
    editor.applyAutocompleteSuggestions({prefix:'@./epi', items:[item]}, 'regular');
    editor.handleInput('s');
    editor.handleInput(key);
    editor.handleInput(key); // coalesce repeated intent
    if (cancel) { editor.focused = false; editor.focused = true; }
    settle({prefix:'@./epis', items:[item]});
    // Allow the real editor's debounce/request lifecycle to complete.
    await new Promise(resolve => setTimeout(resolve, 150));
    assert.equal(editor.getText(), cancel ? '@./epis' : '@./epistemics.md ');
    assert.equal(submitted, 0);
    editor.cancelAutocomplete();
  }
}
// A forced file menu can become a slash-command prefix after Backspace.
// The real provider refuses that refreshed query; refusal must cancel intent.
const directory = mkdtempSync(join(tmpdir(), 'pi-completion-refusal-'));
try {
  writeFileSync(join(directory, 'xa'), '');
  writeFileSync(join(directory, 'xb'), '');
  for (const key of ['\r', '\t']) {
    let renders = 0;
    let submitted = 0;
    const provider = new CombinedAutocompleteProvider([], directory);
    const editor = new Editor({requestRender() { renders++; }}, {borderColor: s => s, selectList: {}});
    editor.focused = true;
    editor.setAutocompleteProvider(provider);
    editor.onSubmit = () => { submitted++; };
    editor.setText('/tmp x');
    const suggestions = await provider.getSuggestions(['/tmp x'], 0, 6, {force:true});
    assert.equal(suggestions.items.length, 2);
    editor.applyAutocompleteSuggestions(suggestions, 'force');
    const before = renders;
    editor.handleInput('\x7f');
    assert.equal(editor.getText(), '/tmp ');
    assert.equal(provider.shouldTriggerFileCompletion(['/tmp '], 0, 5), false);
    editor.handleInput(key);
    assert.equal(editor.isShowingAutocomplete(), false, 'Refused refresh must close stale menu');
    assert.equal(editor.pendingAutocompleteAcceptance, undefined, 'Refused refresh must cancel pending accept');
    assert(renders > before, 'Refused refresh must render the closed menu');
    if (key === '\t') editor.handleInput('\r');
    assert.equal(submitted, 1, 'Enter must submit instead of being swallowed');
    editor.cancelAutocomplete();
  }
} finally { rmSync(directory, {recursive:true, force:true}); }
console.log('PASS: Editor Enter/Tab stale acceptance, coalescing, focus cancellation, forced-query refusal and real provider prefix replacement.');
