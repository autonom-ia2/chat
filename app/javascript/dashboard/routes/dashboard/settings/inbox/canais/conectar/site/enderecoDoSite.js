// #3910 — o endereço do site que a pessoa escreveu. Lido pelo URL do navegador e por métodos de texto, sem regex: com ou
// sem https, com ou sem www, com caminho ou não, vale o domínio. O que não é endereço de site (e-mail, perfil de rede
// social, texto solto) volta com o problema, para a tela dizer o que escrever.
import { vistoNoSite } from '../../../canal/noSeuSite/codigoDoSite';

// Num e-mail destes, o domínio não é o site de ninguém: a tela só pede o endereço.
const EMAIL_GRATUITO = [
  'gmail.com',
  'googlemail.com',
  'hotmail.com',
  'hotmail.com.br',
  'outlook.com',
  'outlook.com.br',
  'live.com',
  'msn.com',
  'yahoo.com',
  'yahoo.com.br',
  'ymail.com',
  'icloud.com',
  'me.com',
  'uol.com.br',
  'bol.com.br',
  'terra.com.br',
];

// O perfil numa rede social não é um site onde dá para colar o código.
const REDES = [
  'instagram.com',
  'facebook.com',
  'fb.com',
  'tiktok.com',
  'wa.me',
  'whatsapp.com',
  'linktr.ee',
  'x.com',
  'twitter.com',
  'youtube.com',
  'linkedin.com',
];

export const semWww = host => (host.startsWith('www.') ? host.slice(4) : host);

const dominioDe = host =>
  host.includes('.') && !host.startsWith('.') && !host.endsWith('.');

const daRede = site =>
  REDES.some(rede => site === rede || site.endsWith(`.${rede}`));

// { site: 'lojaexemplo.com.br', url: 'https://www.lojaexemplo.com.br' }, ou { problema } com 'VAZIO', 'INVALIDO',
// 'REDE_SOCIAL', 'EMAIL_GRATUITO' ou 'EMAIL' (este com `site`: o domínio do e-mail, que costuma ser o site).
export const lerEndereco = texto => {
  const escrito = (texto || '').trim();
  if (!escrito) return { problema: 'VAZIO' };
  if (escrito.startsWith('@')) return { problema: 'REDE_SOCIAL' };
  if (escrito.includes('@') && !escrito.includes('/')) {
    const dominio = semWww(escrito.split('@').pop().toLowerCase());
    // O e-mail de uma rede social também não diz qual é o site: só pede o endereço.
    if (
      !dominioDe(dominio) ||
      EMAIL_GRATUITO.includes(dominio) ||
      daRede(dominio)
    )
      return { problema: 'EMAIL_GRATUITO' };
    return { problema: 'EMAIL', site: dominio };
  }
  if (escrito.includes(' ')) return { problema: 'INVALIDO' };

  let url;
  try {
    url = new URL(escrito.includes('://') ? escrito : `https://${escrito}`);
  } catch {
    return { problema: 'INVALIDO' };
  }
  if (!['http:', 'https:'].includes(url.protocol) || !dominioDe(url.hostname))
    return { problema: 'INVALIDO' };
  const site = semWww(url.hostname);
  if (daRede(site)) return { problema: 'REDE_SOCIAL' };
  return { site, url: `${url.protocol}//${url.host}` };
};

// O domínio, sem www, de um endereço guardado (o `website_url` do canal, a origem do sinal). Vazio se não der para ler.
export const siteDoEndereco = endereco => {
  if (!endereco) return '';
  try {
    const url = new URL(
      endereco.includes('://') ? endereco : `https://${endereco}`
    );
    return semWww(url.hostname);
  } catch {
    return '';
  }
};

// O site (sem www) onde o chat foi visto nos últimos dias (#3687), ou vazio.
export const ondeFoiVisto = caixa => {
  if (!caixa) return '';
  const visita = vistoNoSite(caixa);
  return visita.estado === 'visto' ? siteDoEndereco(visita.site) : '';
};

// O chat foi visto no mesmo site do canal, ou numa parte dele (loja.site.com.br): está no ar. Visto em outro endereço
// não conta (a tela pergunta).
export const vistoNoMesmoSite = caixa => {
  const onde = ondeFoiVisto(caixa);
  const dono = siteDoEndereco(caixa?.website_url);
  return !!onde && !!dono && (onde === dono || onde.endsWith(`.${dono}`));
};
