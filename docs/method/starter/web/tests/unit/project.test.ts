import {expect, test} from 'vitest';
import project from '../../project.json';
import cap from '../../capacitor.config.json';

test('the app and the project agree', () => {
  expect(cap.appId).toBe(project.appId); expect(cap.appName).toBe(project.name);
  expect(project.appId).toMatch(/^[a-z]\w*(\.[a-z]\w*)+$/);
});
