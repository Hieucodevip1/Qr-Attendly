'use strict';
// Generate a LOCAL-ONLY strict rules overlay into ignored build/. Neither
// production rules nor the closed staging rules are changed by this generator.
const fs=require('node:fs');
const path=require('node:path');
const root=path.resolve(__dirname,'..');
function privateDemoRules(source){
  const original="return !exists(path) || get(path).data.get('mustChange', true) == false;";
  if(source.split(original).length!==2)throw new Error('Review private demo rules; strict source changed.');
  const replacement=[
    original.slice(0,-1),
    "        || (request.auth.uid.matches('^demo-k46-[a-z0-9-]+$')",
    "          && request.auth.token.get('email_verified', false) == true",
    "          && request.auth.token.get('email', '').matches('^[a-z0-9-]+@example[.]test$')",
    "          && get(path).data.get('deferEligible', false) == true",
    "          && request.auth.token.get('auth_time', 0) > 0",
    "          && get(path).data.get('deferredAuthTime', -1) == request.auth.token.get('auth_time', 0)",
    "          && request.time < get(path).data.get('deferredUntil', request.time));",
  ].join('\n');
  return source.replace(original,()=>replacement);
}
function generate(){
  const dir=path.join(root,'build');
  fs.mkdirSync(dir,{recursive:true});
  fs.writeFileSync(path.join(dir,'private-demo.rules'),privateDemoRules(fs.readFileSync(path.join(root,'firestore.account-v2.rules'),'utf8')));
  console.log('Generated private emulator rules (no Firebase network access).');
}
if(require.main===module)generate();
module.exports={privateDemoRules};
