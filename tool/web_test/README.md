# Browser test page

How good and how fast is Darkroom in a phone browser? One page: live view
with Soft 400's look, a shutter, one photo developed by Film Engine 2's own
shaders in WebGL2, and numbers to copy. A private Claude page of Luca's; not
part of the app or its builds.

    dart run tool/web_test/bake.dart > film.json
    python3 tool/web_test/build.py film.json index.html
    node tool/web_test/check.js index.html [half]

`check.js` compares the engine with the app's reference pictures
(`test/fixtures/fe2`); build again after a shader or stock change.
Not in the page: the light reading and the scene's brightness (every photo is
developed as daylight).
