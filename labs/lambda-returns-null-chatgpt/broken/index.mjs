// The mistake, made on purpose: the handler starts the request and never returns it.
export const handler = async () => {
  fetch("http://prices:8000/price.json")
    .then(r => r.json())
    .then(p => ({ total: p.price * 2 }));
};
