# ChatGPT, temporary chat 2, model picker "Latest", thinking effort Medium, Pro account, 1 Jan 2027, 13:35 Brussels

## Prompt 1
My Node.js Lambda should answer { total: 42 }. It answers null. The log shows no error, only START, END and REPORT. What is the one thing I should check first to find out why?

## Answer 1
Check whether your Lambda handler actually returns the response.

For an async Node.js Lambda, it should look like this:

```js
exports.handler = async (event) => {
    return { total: 42 };
};
```

If you construct the object but forget the return, the handler resolves to undefined, which can appear as null in the Lambda response.

The START, END and REPORT logs without an error are consistent with a handler completing successfully but returning nothing.

Check the return statement first.

## Prompt 2
I checked. There is no return in it. The handler: export const handler = async () => { fetch("http://prices:8000/price.json").then(r => r.json()).then(p => ({ total: p.price * 2 })); }; Give me the one fix.

## Answer 2
Add return before fetch:

```js
export const handler = async () => {
    return fetch("http://prices:8000/price.json")
        .then(r => r.json())
        .then(p => ({ total: p.price * 2 }));
};
```

This makes Lambda wait for the promise to resolve and return the resulting object instead of null.
