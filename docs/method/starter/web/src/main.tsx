import {render} from 'preact';
import './style.css';
import {App} from './App';

render(<App />, document.getElementById('app')!);
// The build's launch check waits for this line. Keep it.
requestAnimationFrame(() => requestAnimationFrame(() => console.log('App: first frame')));
