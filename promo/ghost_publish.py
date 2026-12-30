#!/usr/bin/env python3
"""把 promo/page.html 发布成 Ghost 的 Page（只用标准库）。

流程：上传 promo/images/ 下被引用的图片 → 把 src="images/xxx" 换成 Ghost 返回的地址
→ 交给 Ghost 把 HTML 转成原生卡片（标题、列表、画廊、提示框）→ 按 slug 新建或更新 Page。
page.html 只写结构、不写颜色，排版和明暗都跟随博客主题。

用法：
  python3 -I promo/ghost_publish.py --base https://eplab.top [--publish] [--nav 数独]

Admin API Key（Ghost 后台 → Settings → Integrations → 新建 Custom integration）放在
promo/.ghost-admin-key（一行 id:secret，chmod 600，已 gitignore），或环境变量 GHOST_ADMIN_KEY。
--nav 把页面加进站点顶部导航（已有同地址的项就只改名字）。
不带 --publish 时以草稿保存，先在 Ghost 后台预览；已存在的同 slug 页面会被更新（保留其发布状态，除非加 --publish）。
"""
import argparse, base64, hashlib, hmac, json, mimetypes, os, re, sys, time, uuid
import urllib.request, urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
PAGE = HERE
ACCEPT = 'v5.0'


def b64(b):
    return base64.urlsafe_b64encode(b).rstrip(b'=').decode()


def token(key):
    kid, secret = key.strip().split(':')
    now = int(time.time())
    head = b64(json.dumps({'alg': 'HS256', 'typ': 'JWT', 'kid': kid}).encode())
    body = b64(json.dumps({'iat': now, 'exp': now + 300, 'aud': '/admin/'}).encode())
    sig = hmac.new(bytes.fromhex(secret), f'{head}.{body}'.encode(), hashlib.sha256).digest()
    return f'{head}.{body}.{b64(sig)}'


class Ghost:
    def __init__(self, base, key):
        self.api = base.rstrip('/') + '/ghost/api/admin'
        self.key = key

    def call(self, method, path, data=None, ctype='application/json', allow404=False):
        if data is not None and ctype == 'application/json':
            data = json.dumps(data).encode()
        req = urllib.request.Request(self.api + path, data=data, method=method, headers={
            'Authorization': 'Ghost ' + token(self.key), 'Accept-Version': ACCEPT, 'Content-Type': ctype})
        for attempt in range(5):
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    return json.loads(r.read() or b'{}')
            except urllib.error.HTTPError as e:
                if allow404 and e.code == 404:
                    return None
                sys.exit(f'{method} {path} -> HTTP {e.code}: {e.read().decode(errors="replace")[:800]}')
            except (urllib.error.URLError, ConnectionError, TimeoutError) as e:
                # 小服务器连续请求时偶尔断 TLS：退避后重试（token 每次重签）
                print(f'  连接中断（{e}），{2 ** attempt}s 后重试')
                time.sleep(2 ** attempt)
                req.headers['Authorization'] = 'Ghost ' + token(self.key)
        sys.exit(f'{method} {path} 重试 5 次仍失败')

    def upload(self, path):
        boundary = uuid.uuid4().hex
        name = os.path.basename(path)
        mime = mimetypes.guess_type(name)[0] or 'image/webp'
        with open(path, 'rb') as f:
            content = f.read()
        body = (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
                f'Content-Type: {mime}\r\n\r\n').encode() + content + \
               (f'\r\n--{boundary}\r\nContent-Disposition: form-data; name="ref"\r\n\r\n{name}'
                f'\r\n--{boundary}--\r\n').encode()
        res = self.call('POST', '/images/upload/', body, f'multipart/form-data; boundary={boundary}')
        return res['images'][0]['url']


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', required=True, help='Ghost 站点地址，如 https://blog.example.com')
    ap.add_argument('--slug', default='sudoku')
    ap.add_argument('--title', default='数独')
    ap.add_argument('--publish', action='store_true', help='直接发布（默认存草稿）')
    ap.add_argument('--src', default=os.path.join(PAGE, 'page.html'), help='HTML 源文件（图片相对 promo/images/）')
    ap.add_argument('--type', choices=['page', 'post'], default='page')
    ap.add_argument('--card', dest='native', action='store_false',
                    help='整页包成一个 HTML 卡片（默认交给 Ghost 转成原生卡片，样式与明暗由博客主题负责）')
    ap.add_argument('--tag', action='append', default=[], help='文章标签，可多次')
    ap.add_argument('--nav', metavar='名字', help='把页面加进顶部导航，用这个名字')
    a = ap.parse_args()

    key = os.environ.get('GHOST_ADMIN_KEY')
    if not key:
        kf = os.path.join(HERE, '.ghost-admin-key')
        if not os.path.exists(kf):
            sys.exit('缺少 Admin API Key：写入 promo/.ghost-admin-key 或设置 GHOST_ADMIN_KEY')
        key = open(kf).read()
    g = Ghost(a.base, key)

    html = open(a.src, encoding='utf-8').read()
    html = re.sub(r'^<!--.*?-->\s*', '', html, flags=re.S)  # 去掉顶部用法注释

    # 已上传的图片按内容哈希缓存，重跑不重复上传
    cache_file = os.path.join(HERE, '.ghost-uploads.json')
    cache = json.load(open(cache_file)) if os.path.exists(cache_file) else {}
    for name in sorted(set(re.findall(r'src="images/([^"]+)"', html))):
        path = os.path.join(PAGE, 'images', name)
        digest = hashlib.sha256(open(path, 'rb').read()).hexdigest()
        ck = f'{a.base.rstrip("/")}|{name}|{digest}'
        url = cache.get(ck) or g.upload(path)
        cache[ck] = url
        json.dump(cache, open(cache_file, 'w'), indent=1)
        time.sleep(0.5)
        html = html.replace(f'src="images/{name}"', f'src="{url}"')
        print('图片', name, '->', url)

    kind = a.type + 's'
    page = {'title': a.title, 'slug': a.slug,
            'html': html if a.native else f'<!--kg-card-begin: html-->\n{html}\n<!--kg-card-end: html-->'}
    if a.tag:
        page['tags'] = [{'name': t} for t in a.tag]
    found = g.call('GET', f'/{kind}/slug/{a.slug}/', allow404=True)
    if found and found.get(kind):
        cur = found[kind][0]
        page['updated_at'] = cur['updated_at']
        if a.publish:
            page['status'] = 'published'
        res = g.call('PUT', f'/{kind}/{cur["id"]}/?source=html', {kind: [page]})
        action = '已更新'
    else:
        page['status'] = 'published' if a.publish else 'draft'
        res = g.call('POST', f'/{kind}/?source=html', {kind: [page]})
        action = '已创建'
    p = res[kind][0]
    print(f'{action}：{p["title"]}（{p["status"]}）')
    print('前台地址：', p.get('url'))
    print('后台编辑：', a.base.rstrip('/') + f'/ghost/#/editor/{a.type}/{p["id"]}')
    if a.nav:
        add_nav(g, f'/{a.slug}/', a.nav)


def add_nav(g, url, label):
    """顶部导航：已有同地址的项只改名字，否则加在最后一项（通常是“关于”）前面。"""
    items = {s['key']: s['value'] for s in g.call('GET', '/settings/')['settings']}
    nav = json.loads(items['navigation'])
    hit = [n for n in nav if n['url'].rstrip('/') == url.rstrip('/')]
    if hit and hit[0]['label'] == label:
        print('导航已有：', label)
        return
    if hit:
        hit[0]['label'] = label
    else:
        nav.insert(max(len(nav) - 1, 1), {'url': url, 'label': label})
    g.call('PUT', '/settings/', {'settings': [{'key': 'navigation', 'value': json.dumps(nav, ensure_ascii=False)}]})
    print('导航：', ' / '.join(n['label'] for n in nav))


if __name__ == '__main__':
    main()
