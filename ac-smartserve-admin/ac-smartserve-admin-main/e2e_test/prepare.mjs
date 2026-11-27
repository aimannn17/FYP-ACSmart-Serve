// Copies the CURRENT security rules and payment server code into this
// folder before the tests run, so the tests always check the real files.
import { copyFileSync } from 'node:fs';

copyFileSync('../firestore.rules', 'firestore.rules');
copyFileSync('../functions/index.js', 'index.js');
copyFileSync('../functions/period.js', 'period.js');
console.log('Copied firestore.rules, functions/index.js and functions/period.js');
