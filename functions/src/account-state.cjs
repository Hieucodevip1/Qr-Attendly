'use strict';
const {AttendanceError}=require('./attendance.cjs');
const controlRef=(db,uid)=>db.collection('account_controls').doc(uid);
const accountOpen=data=>!data||data.status==='active';
const accountClosing=data=>['closing','deleted'].includes(data?.status);
async function assertAccountOpen(tx,db,uid){
  if(!accountOpen((await tx.get(controlRef(db,uid))).data()))
    throw new AttendanceError(403,'ACCOUNT_RESTRICTED','Account access restricted.');
}
module.exports={controlRef,accountOpen,accountClosing,assertAccountOpen};
