'use strict';
// Per-runtime bulkhead, not a distributed quota or a circuit breaker.
// No waiting queue, no identity cache, and no effect on QR or other routes.
function createAnalyticsAdmission({totalLimit=16,staffLimit=4}={}){
  if(!Number.isInteger(totalLimit)||totalLimit<1||!Number.isInteger(staffLimit)||staffLimit<1||staffLimit>totalLimit)
    throw new Error('Invalid analytics admission limits.');
  let total=0,staff=0;
  return {
    tryAcquire(isStaff){
      if(total>=totalLimit||(isStaff&&staff>=staffLimit))return null;
      total++;
      if(isStaff)staff++;
      let released=false;
      return ()=>{
        if(released)return;
        released=true;
        total--;
        if(isStaff)staff--;
      };
    },
  };
}
module.exports={createAnalyticsAdmission};
