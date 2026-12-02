// Commit to Cloud: the page's only script.
// config.json says where the API is:
//   - On Amazon S3 + CloudFront, the pipeline writes the stage's API URL into it.
//   - In a container, the server returns an empty apiUrl, so the page calls its own origin.
const $ = (id) => document.getElementById(id);
let apiUrl = '';

async function api(path, options = {}) {
  const res = await fetch(apiUrl + path, {
    ...options,
    headers: { accept: 'application/json', ...options.headers },
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error || `Request failed (${res.status})`);
  showServedBy(res.headers.get('x-served-by'));
  return body;
}

// Containers add an x-served-by header (the container's host name). Refresh on EKS to see it change.
function showServedBy(host) {
  if (!host) return;
  $('served-by').textContent = host;
  $('served-by-fact').hidden = false;
}

const LABELS = { ecs: 'Amazon ECS', eks: 'Amazon EKS' };

// Lambda: Commit -> GitHub Actions -> dev -> prod.
// Containers: Commit -> GitHub Actions -> Amazon ECR -> Amazon ECS or EKS.
function drawPipeline(stage) {
  const steps = stage === 'dev' || stage === 'prod'
    ? ['Commit', 'GitHub Actions', 'dev', 'prod']
    : ['Commit', 'GitHub Actions', 'Amazon ECR', stage];
  const here = steps.indexOf(stage);
  $('pipeline').replaceChildren(...steps.flatMap((name, i) => {
    const step = document.createElement('span');
    step.className = 'step';
    step.textContent = LABELS[name] ?? name;
    if (i <= here) step.classList.add('done');
    if (i === here) step.classList.add('here', stage);
    if (i === 0) return [step];
    const arrow = document.createElement('span');
    arrow.className = 'arrow';
    arrow.textContent = '→';
    return [arrow, step];
  }));
}

async function loadInfo() {
  const info = await api('/');
  $('message').textContent = info.message;
  $('stage').textContent = info.stage;
  $('stage').className = `badge ${info.stage}`;
  $('stage-name').textContent = info.stage;
  $('runtime').textContent = info.runtime ?? 'AWS Lambda';
  $('version').textContent = String(info.version).slice(0, 7);
  $('version').title = info.version;
  document.title = `Commit to Cloud (${info.stage})`;
  drawPipeline(info.stage);
}

async function loadItems() {
  const { items } = await api('/items');
  items.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
  $('items').replaceChildren(...items.map((item) => {
    const li = document.createElement('li');
    const name = document.createElement('span');
    const when = document.createElement('span');
    name.textContent = item.name; // textContent, never innerHTML: item names are user input
    when.className = 'when';
    when.textContent = new Date(item.createdAt).toLocaleString();
    li.append(name, when);
    return li;
  }));
  $('empty').hidden = items.length > 0;
}

$('add').addEventListener('submit', async (event) => {
  event.preventDefault();
  const button = event.submitter;
  button.disabled = true;
  $('error').textContent = '';
  try {
    await api('/items', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ name: $('name').value.trim() }),
    });
    $('name').value = '';
    await loadItems();
  } catch (err) {
    $('error').textContent = err.message;
  } finally {
    button.disabled = false;
  }
});

async function start() {
  const config = await fetch('config.json').then((res) => (res.ok ? res.json() : {})).catch(() => ({}));
  apiUrl = (config.apiUrl ?? '').replace(/\/$/, '');
  loadInfo().catch((err) => { $('message').textContent = 'Could not reach the API'; $('error').textContent = err.message; });
  loadItems().catch((err) => { $('error').textContent = err.message; });
}

start();
