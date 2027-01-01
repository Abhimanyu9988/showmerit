export const handler = async () => {
    return fetch("http://prices:8000/price.json")
        .then(r => r.json())
        .then(p => ({ total: p.price * 2 }));
};
