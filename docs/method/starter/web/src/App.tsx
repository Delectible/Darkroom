import project from '../project.json';

// The empty first screen. Replace it with this project's own.
export const App = () => <main><h1>{project.name}</h1><p>{project.about}</p></main>;
