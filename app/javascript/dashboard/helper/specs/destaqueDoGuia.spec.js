import fs from 'fs';
import path from 'path';
import { parse } from 'yaml';
import { DESTAQUE_DO_CANAL } from 'dashboard/routes/dashboard/settings/inbox/canais/adicionar/destaqueDoCanal';
import { acharDestaque } from '../destaqueDoGuia';

const RAIZ = process.cwd();
const ler = arquivo => fs.readFileSync(path.join(RAIZ, arquivo), 'utf8');

const PREFIXO = '- highlight: `';
const doManual = ler('lib/operator_guide/porques.md')
  .split('\n')
  .filter(linha => linha.startsWith(PREFIXO))
  .map(linha => linha.slice(PREFIXO.length).split('`')[0])
  .filter(nome => nome !== '—');
const daTrilha = parse(ler('config/onboarding/trilha.yml')).passos.map(
  passo => passo.alvo_destaque
);

// Nas campanhas o botão mora na moldura, que recebe o nome por `guia`.
const MARCAS = [' data-guia="', ' guia="'];
const PAINEL = path.join(RAIZ, 'app/javascript/dashboard');
const marcados = new Set(Object.values(DESTAQUE_DO_CANAL));
fs.readdirSync(PAINEL, { recursive: true })
  .filter(arquivo => arquivo.endsWith('.vue'))
  .forEach(arquivo => {
    const texto = fs.readFileSync(path.join(PAINEL, arquivo), 'utf8');
    MARCAS.flatMap(marca => texto.split(marca).slice(1)).forEach(resto =>
      marcados.add(resto.split('"')[0])
    );
    // Marca que depende da tela: os nomes entre aspas simples da expressão.
    texto
      .split(' :data-guia="')
      .slice(1)
      .flatMap(resto => resto.split('"')[0].split("'"))
      .filter((_, indice) => indice % 2)
      .forEach(nome => marcados.add(nome));
  });

describe('destaques do Guia ("é aqui")', () => {
  it('todo destaque do manual e dos primeiros passos existe em alguma tela', () => {
    expect(doManual.length).toBeGreaterThan(50);
    expect(daTrilha).toHaveLength(9);
    const quebrados = [...doManual, ...daTrilha].filter(
      nome => !marcados.has(nome)
    );
    expect(quebrados).toEqual([]);
  });

  it('nenhuma marca sobra na tela sem alguém que aponte para ela', () => {
    const usados = new Set([...doManual, ...daTrilha]);
    expect([...marcados].filter(nome => !usados.has(nome))).toEqual([]);
  });
});

describe('acharDestaque', () => {
  // O jsdom não desenha: quem tem `data-escondido` fica como fora da tela.
  beforeEach(() => {
    vi.spyOn(HTMLElement.prototype, 'offsetParent', 'get').mockImplementation(
      function pai() {
        return this.closest('[data-escondido]') ? null : document.body;
      }
    );
    vi.spyOn(Element.prototype, 'getClientRects').mockReturnValue([{}]);
  });
  afterEach(() => {
    vi.restoreAllMocks();
    document.body.innerHTML = '';
  });

  it('acha pelo nome, em qualquer idioma, e pula o que não aparece', () => {
    document.body.innerHTML = `
      <button data-guia="novo" data-escondido>New</button>
      <button data-guia="novo" id="certo">New</button>`;
    expect(acharDestaque('novo')).toEqual({
      elemento: document.getElementById('certo'),
      abre: false,
    });
    expect(acharDestaque('outro')).toBeNull();
  });

  it('com o item dentro de um menu fechado, aponta o botão que abre', () => {
    document.body.innerHTML = `
      <button data-guia-abre="canais novo" id="menu">Menu</button>
      <button data-guia="novo" data-escondido id="item">Novo</button>`;
    expect(acharDestaque('novo')).toEqual({
      elemento: document.getElementById('menu'),
      abre: true,
    });
    const menu = document.getElementById('menu');
    expect(acharDestaque('novo', [menu])).toBeNull();

    document.getElementById('item').removeAttribute('data-escondido');
    expect(acharDestaque('novo').elemento.id).toBe('item');
  });

  it('com o item no menu fechado do celular, aponta o botão do menu', () => {
    document.body.innerHTML = `
      <aside inert><button data-guia="novo" id="item">Novo</button></aside>
      <button data-guia-abre="menu-do-celular" id="menu">Menu</button>`;
    expect(acharDestaque('novo').elemento.id).toBe('menu');
    expect(acharDestaque('outro')).toBeNull();

    document.querySelector('aside').removeAttribute('inert');
    expect(acharDestaque('novo').elemento.id).toBe('item');
  });
});
