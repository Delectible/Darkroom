import {render} from 'preact';
import './style.css';
import {App} from './App';

render(<App />, document.getElementById('app')!);
// The build's launch check waits for this line. Keep it.
requestAnimationFrame(() => requestAnimationFrame(() => {
  console.log('App: first frame');
  // The first picture (index.html) makes way. Better still: let the app's own opening start from it.
  const ff = document.getElementById('ff');
  if (ff) { ff.style.opacity = '0'; ff.style.pointerEvents = 'none'; setTimeout(() => ff.remove(), 300); }
}));
