# ChatGPT, temporary chat 1, model picker "Latest", thinking effort Medium, Pro account, 1 Jan 2027, 13:34 Brussels

## Prompt 1
My Node.js Lambda should answer { total: 42 }. It answers null. The log shows no error, only START, END and REPORT. What is the one thing I should check first to find out why?

## Answer 1
**Check whether your Lambda handler actually returns the object.**

```js
exports.handler = async (event) => {
    return { total: 42 };
};
```

If you forgot the return, or returned the object inside a nested callback rather than from the handler itself, Lambda can complete successfully and respond with null.

That would explain why your logs show only START, END, and REPORT, without any errors.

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
