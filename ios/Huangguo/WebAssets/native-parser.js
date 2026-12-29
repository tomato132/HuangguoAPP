'use strict';

window.HGNative = (() => {
  const asArray = value => Array.isArray(value) ? value : [];
  const text = node => (node?.textContent || '').replace(/\s+/g, ' ').trim();
  const first = (root, selector) => selector ? root.querySelector(selector) : null;
  const all = (root, selector) => selector ? Array.from(root.querySelectorAll(selector)) : [];
  const attr = (node, name) => name ? (node?.getAttribute(name) || '') : '';
  const relative = (value, origin) => {
    if (!value) return '';
    try { const url = new URL(value, origin); return url.pathname + url.search; }
    catch { return ''; }
  };
  const absolute = (value, origin) => value ? new URL(value, origin).href : '';
  const selector = (profile, name) => profile.selectors?.[name] || '';
  const attribute = (profile, name) => profile.attributes?.[name] || '';
  const contentData = (document, profile) => {
    const node = first(document, selector(profile, 'content'));
    if (!node) return {};
    let raw = node.textContent.trim();
    if (!raw.startsWith('{')) {
      const start = raw.indexOf('{'), end = raw.lastIndexOf('}');
      if (start >= 0 && end > start) raw = raw.slice(start, end + 1);
    }
    try { return JSON.parse(raw); } catch { return {}; }
  };
  const cover = (card, profile) => {
    const image = first(card, selector(profile, 'cover'));
    return attr(image, attribute(profile, 'cover')) || attr(image, attribute(profile, 'coverFallback'));
  };
  const cards = (root, profile, category = '') => {
    const items = [], seen = new Set();
    for (const card of all(root, selector(profile, 'cards'))) {
      const id = attr(card, attribute(profile, 'id'));
      if (!/^\d+$/.test(id) || seen.has(id)) continue;
      seen.add(id);
      const titleNode = first(card, selector(profile, 'title'));
      if (titleNode) all(titleNode, selector(profile, 'removeTitle')).forEach(node => node.remove());
      const title = text(titleNode) || attr(card, attribute(profile, 'title')) || `剧集 ${id}`;
      const item = {
        id,
        title,
        cover: cover(card, profile),
        description: text(first(card, selector(profile, 'description'))),
        score: text(first(card, selector(profile, 'score'))),
        episodeLabel: text(first(card, selector(profile, 'episodeLabel')))
      };
      const mapped = category || profile.categoryMap?.[attr(card, attribute(profile, 'type'))] || '';
      if (mapped) item.category = mapped;
      item.tags = all(card, selector(profile, 'tags')).slice(0, 3).map(tag => {
        all(tag, selector(profile, 'removeTag')).forEach(node => node.remove());
        return text(tag);
      }).filter(Boolean);
      items.push(item);
    }
    return items;
  };
  const listing = (profile, currentPage, category = '') => {
    const result = {items: cards(document, profile, category)};
    const totalNode = first(document, selector(profile, 'pageTotal'));
    let total = parseInt((text(totalNode).match(/\d+/) || ['0'])[0], 10);
    if (!total) {
      const raw = attr(first(document, selector(profile, 'panelTotal')), attribute(profile, 'panelTotal'));
      total = parseInt((raw.match(/\d+/) || ['0'])[0], 10);
    }
    result.total = total;
    let next = null;
    for (const link of all(document, selector(profile, 'pager'))) {
      const match = attr(link, 'href').match(/\/(\d+)\/$/);
      if (!match) continue;
      const number = parseInt(match[1], 10);
      if (number > currentPage && (next === null || number < next)) next = number;
    }
    result.nextPage = next;
    return result;
  };
  const home = profile => {
    const result = {
      featured: [], items: cards(document, profile), homepageOriginal: [],
      homepageOriginalTitle: '', homepageOriginalPath: ''
    };
    const hero = first(document, selector(profile, 'hero'));
    if (hero) {
      try {
        const slides = JSON.parse(hero.textContent);
        for (const slide of asArray(slides)) {
          if (!slide || slide.isAd || Number(slide.adId || 0)) continue;
          const match = relative(slide.href, profile.origin).match(/^\/video\/(\d+)\//);
          if (!match) continue;
          result.featured.push({
            id: match[1], title: slide.title || '', cover: slide.cover || '',
            description: slide.desc || '', score: slide.score || '', episodeLabel: slide.episode || ''
          });
        }
      } catch {}
    }
    const names = profile.sectionNames || {};
    for (const section of all(document, selector(profile, 'sections'))) {
      const heading = text(first(section, selector(profile, 'sectionTitle')));
      if (heading === names.recommend) result.homepageRecommend = cards(section, profile);
      if (heading === names.newest) result.homepageNewest = cards(section, profile);
      if (heading === names.hot) result.homepageHotSection = cards(section, profile);
      if (heading === names.original) {
        result.homepageOriginal = cards(section, profile);
        result.homepageOriginalTitle = heading;
        result.homepageOriginalPath = relative(attr(first(section, selector(profile, 'sectionMore')), 'href'), profile.origin);
      }
    }
    return result;
  };
  const topics = profile => {
    const items = [], seen = new Set();
    for (const card of all(document, selector(profile, 'topicCards'))) {
      const match = attr(card, 'href').match(/\/topics\/([^/\"]+)\//);
      if (!match || seen.has(match[1])) continue;
      seen.add(match[1]);
      const image = first(card, 'img');
      const meta = text(first(card, selector(profile, 'topicMeta')));
      items.push({
        slug: match[1],
        title: text(first(card, selector(profile, 'topicTitle'))) || attr(image, 'alt') || '专题',
        cover: attr(image, 'data-src') || attr(image, 'src'),
        count: parseInt((meta.match(/\d+/) || ['0'])[0], 10),
        description: text(first(card, selector(profile, 'topicDesc')))
      });
    }
    return {items, total: items.length};
  };
  const topic = (profile, page) => {
    const result = listing(profile, page);
    const heading = text(first(document, '.hg-breadcrumb__current')) || text(first(document, 'h1'));
    result.title = heading.replace(/介绍$/, '').trim();
    return result;
  };
  const rank = (profile, kind) => {
    const items = [], seen = new Set();
    for (const card of all(document, selector(profile, 'rankCards'))) {
      const id = attr(card, 'data-track-id');
      if (!/^\d+$/.test(id) || seen.has(id)) continue;
      seen.add(id);
      const image = first(card, 'img');
      items.push({
        id,
        title: text(first(card, selector(profile, 'rankTitle'))) || attr(card, 'data-track-title') || `剧集 ${id}`,
        cover: attr(image, 'data-src') || attr(image, 'src'),
        episodeLabel: text(first(card, selector(profile, 'rankEpisode'))),
        score: text(first(card, selector(profile, 'rankScore')))
      });
    }
    return {items, total: items.length, nextPage: null, kind};
  };
  const original = (profile, currentPath, currentPage) => {
    const result = listing(profile, currentPage);
    const tabs = [], seen = new Set();
    for (const link of all(document, selector(profile, 'channelTabs'))) {
      const path = relative(attr(link, 'href'), profile.origin);
      if (!path || seen.has(path) || !text(link)) continue;
      seen.add(path);
      tabs.push({
        path, title: text(link),
        active: link.classList.contains('is-active') || attr(link, 'aria-current').toLowerCase() === 'page' || path.replace(/\/+$/, '') === currentPath.replace(/\/+$/, '')
      });
    }
    result.path = currentPath;
    result.tab = tabs.find(tab => tab.active)?.path || '';
    result.tabs = tabs;
    let nextPath = '';
    for (const link of all(document, selector(profile, 'pager'))) {
      const href = attr(link, 'href');
      const match = href.match(/\/(\d+)\/$/);
      if (match && parseInt(match[1], 10) === currentPage + 1) {
        nextPath = relative(href, profile.origin);
        break;
      }
    }
    result.nextPath = nextPath || null;
    if (!nextPath && result.nextPage === null) result.nextPage = currentPage + 1;
    return result;
  };
  const detail = (profile, id) => {
    const data = contentData(document, profile);
    if (String(data.id || '') !== id) throw new Error('剧集详情不匹配');
    const episodes = [], seen = new Set();
    const pattern = new RegExp(`^/video/${id}/(?:ep-(\\d+)/)?$`);
    for (const link of all(document, selector(profile, 'episodeLinks'))) {
      const href = attr(link, 'href');
      const match = relative(href, profile.origin).match(pattern);
      if (!match) continue;
      const number = match[1] ? parseInt(match[1], 10) : 1;
      if (seen.has(number)) continue;
      seen.add(number);
      episodes.push({number, url: absolute(href, profile.origin)});
    }
    if (!episodes.length) throw new Error('未找到选集列表');
    return {
      id,
      title: data.title || `剧集 ${id}`,
      cover: data.coverSrc || data.posterSrc || '',
      description: data.description || '',
      score: text(first(document, selector(profile, 'detailScore'))),
      tags: asArray(data.tags).slice(0, 5).map(String).filter(Boolean),
      episodeLabel: `共 ${episodes.length} 集`,
      episodes
    };
  };
  const episode = (profile, id, number) => {
    const data = contentData(document, profile);
    let source = String(data.videoSrc || '').trim();
    if (source.startsWith('//')) source = `https:${source}`;
    if (!source) {
      const html = document.documentElement.innerHTML;
      const patterns = [
        /"videoSrc"\s*:\s*"([^"]+)"/, /"video_src"\s*:\s*"([^"]+)"/,
        /"playUrl"\s*:\s*"([^"]+)"/, /"play_url"\s*:\s*"([^"]+)"/,
        /(https?:\/\/[^"'\s\\]+\.(?:m3u8|mp4)[^"'\s\\]*)/
      ];
      for (const pattern of patterns) {
        const match = html.match(pattern);
        if (match) { source = match[1].replaceAll('\\/', '/').replaceAll('\\u0026', '&'); break; }
      }
    }
    return {
      id, episode: number,
      title: data.title || `剧集 ${id}`,
      source,
      cover: data.coverSrc || data.posterSrc || '',
      cdnAuthKey: data.cdnAuthKey || '',
      cdnAuthValue: data.cdnAuthValue || '',
      cdnApp: data.cdnApp || '',
      nextUrl: attr(first(document, selector(profile, 'next')), 'href')
    };
  };
  const coverDelivery = () => {
    const node = document.getElementById('crypto-image-config');
    if (!node) return {};
    try { return JSON.parse(node.textContent).cdn || {}; } catch { return {}; }
  };
  return {listing, home, topics, topic, rank, original, detail, episode, coverDelivery};
})();
