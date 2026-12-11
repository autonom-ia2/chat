import {
  CAIU,
  contagemNaLinha,
  deForaNoCartao,
  dominioDoSite,
  estadoDoCaiu,
  nomeDaPagina,
  paginasParaVer,
  podeLerOSiteTodo,
  podeUsarSoAColada,
  continuadosNaLista,
  siteLido,
  sitesQueCairamDeNovo,
} from '../../utils/siteLido';
import { nomeDaFonte } from '../../utils/pagina';

// #3543 — o site colado é lido inteiro (até 20 páginas). Daqui saem os números e nomes que a linha e o cartão mostram.
const pagina = (caminho, titulo = '') => ({
  titulo,
  url: `https://hub2you.ai${caminho}`,
});
const lidas = n =>
  Array.from({ length: n }, (_, i) => pagina(`/p${i}`, `Página ${i}`));
const site = (dados = {}, extra = {}) => ({
  id: 9,
  source_type: 'link',
  reference: 'https://www.hub2you.ai/planos?utm_source=ig',
  status: 'ready',
  metadata: { site: { teto: 20, ...dados } },
  ...extra,
});

describe('siteLido', () => {
  it('names the site by its domain, without https, www or the query', () => {
    expect(dominioDoSite('https://www.hub2you.ai/planos?utm_source=ig')).toBe(
      'hub2you.ai'
    );
    expect(dominioDoSite('https://loja.com.br')).toBe('loja.com.br');
    expect(dominioDoSite('não é endereço')).toBe('não é endereço');
  });

  it('names a page by its real title, or by the last part of the address as it is', () => {
    expect(nomeDaPagina(pagina('/planos', ' Planos e preços '))).toBe(
      'Planos e preços'
    );
    expect(nomeDaPagina(pagina('/blog/whatsapp-oficial'))).toBe(
      'whatsapp-oficial'
    );
    expect(nomeDaPagina(pagina('/sobre_n%C3%B3s/'))).toBe('sobre_nós');
    expect(nomeDaPagina(pagina('/'))).toBe('hub2you.ai');
  });

  it('is null for a file and for a site read before the whole-site reading', () => {
    expect(siteLido({ source_type: 'pdf', metadata: { site: {} } })).toBeNull();
    expect(siteLido(site(undefined, { metadata: {} }))).toBeNull();
  });

  it('keeps the addresses with nothing to read apart, out of the total (#3665)', () => {
    const lido = siteLido(
      site({
        lidas: lidas(1),
        nao_lidas: [{ ...pagina('/sobre/'), motivo: 'sem_texto' }],
        total: 1,
      })
    );
    expect(lido.naoLidas).toHaveLength(1);
    expect(lido.total).toBe(1);
    expect(siteLido(site({ lidas: lidas(1) })).naoLidas).toEqual([]);
  });

  it('counts the pages read, left out and that did not open', () => {
    const lido = siteLido(
      site({
        lidas: lidas(20),
        de_fora: lidas(14),
        total: 34,
      })
    );
    expect(lido).toEqual(
      expect.objectContaining({
        dominio: 'hub2you.ai',
        total: 34,
        teto: 20,
        peloTamanho: false,
        soAColada: false,
      })
    );
    expect(lido.lidas).toHaveLength(20);
    expect(lido.deFora).toHaveLength(14);
  });

  it('never shows a total smaller than what it found', () => {
    const lido = siteLido(
      site({ lidas: lidas(11), caiu: [pagina('/contato')], total: 0 })
    );
    expect(lido.total).toBe(12);
  });

  it('knows it was the size ceiling when it left pages out before 20', () => {
    expect(
      siteLido(site({ lidas: lidas(12), de_fora: lidas(3) })).peloTamanho
    ).toBe(true);
    // 19 lidas e 1 que não abriu: foi o teto de 20, não o de tamanho.
    expect(
      siteLido(site({ lidas: lidas(19), caiu: lidas(1), de_fora: lidas(14) }))
        .peloTamanho
    ).toBe(false);
    // O motivo do servidor vence a dedução.
    expect(
      siteLido(
        site({
          lidas: lidas(12),
          de_fora: lidas(3),
          motivo_de_fora: 'paginas',
        })
      ).peloTamanho
    ).toBe(false);
  });

  it('counts in the status line only more than one page, and not when only the pasted one is used', () => {
    expect(contagemNaLinha(siteLido(site({ lidas: lidas(12) })))).toBe(12);
    expect(contagemNaLinha(siteLido(site({ lidas: lidas(1) })))).toBe(0);
    expect(
      contagemNaLinha(siteLido(site({ lidas: lidas(1), so_a_colada: true })))
    ).toBe(0);
    expect(contagemNaLinha(null)).toBe(0);
  });

  it('with a page that did not open, the Pronto has no count but the pages can still be seen', () => {
    const lido = siteLido(site({ lidas: lidas(11), caiu: lidas(1) }));
    expect(contagemNaLinha(lido)).toBe(0);
    expect(paginasParaVer(lido)).toBe(11);
  });

  it('the material is called by the domain once the whole site is read', () => {
    expect(nomeDaFonte(site({ lidas: lidas(12) }))).toBe('hub2you.ai');
    expect(
      nomeDaFonte({
        source_type: 'link',
        reference: 'https://loja.com.br/x',
        metadata: {},
      })
    ).toBe('loja.com.br/x');
  });

  // #3675 — o site que não foi lido inteiro aparece sem https://, www nem ?utm=; o caminho fica.
  it('a site not read whole is shown by its short address', () => {
    const curto = reference =>
      nomeDaFonte({ source_type: 'link', reference, status: 'failed' });
    expect(curto('https://www.loja.com.br/')).toBe('loja.com.br');
    // A busca que muda a página fica: duas páginas do mesmo site não viram o mesmo nome.
    expect(curto('https://loja.com.br/?page_id=2&fbclid=x')).toBe(
      'loja.com.br?page_id=2'
    );
    expect(curto('https://loja.com.br/precos/?utm_source=ig')).toBe(
      'loja.com.br/precos'
    );
    expect(curto('nao e endereco')).toBe('nao e endereco');
    expect(nomeDaFonte({ source_type: 'file', reference: 'tabela.pdf' })).toBe(
      'tabela.pdf'
    );
  });

  it('promises the hour while the new try is ahead, says it is trying for 30 minutes, then gives the ways out', () => {
    const agora = new Date('2026-12-10T15:00:00Z');
    const caida = (extra = {}) =>
      siteLido(
        site({
          lidas: lidas(11),
          caiu: lidas(1),
          nova_tentativa_em: '2026-12-10T15:40:00Z',
          ...extra,
        })
      );
    expect(estadoDoCaiu(caida(), agora)).toBe(CAIU.AGENDADO);
    expect(estadoDoCaiu(caida(), new Date('2026-12-10T16:00:00Z'))).toBe(
      CAIU.TENTANDO
    );
    expect(estadoDoCaiu(caida(), new Date('2026-12-10T16:11:00Z'))).toBe(
      CAIU.DESISTIU
    );
    expect(estadoDoCaiu(caida({ nova_tentativa_em: null }), agora)).toBe(
      CAIU.DESISTIU
    );
    expect(estadoDoCaiu(caida({ desistiu: true }), agora)).toBe(CAIU.DESISTIU);
    expect(estadoDoCaiu(siteLido(site({ lidas: lidas(11) })), agora)).toBe('');
  });

  it('builds the card of each ready site whose page did not open again, the same for the drawer and the page', () => {
    const caida = site({
      lidas: lidas(3),
      caiu: lidas(1),
      nova_tentativa_em: '2026-12-10T15:40:00Z',
    });
    expect(
      sitesQueCairamDeNovo([caida], Date.parse('2026-12-10T15:50:00Z'))
    ).toEqual([]);
    expect(
      sitesQueCairamDeNovo([caida], Date.parse('2026-12-10T16:11:00Z')).map(
        cartao => [cartao.id, cartao.tipo, cartao.fontes]
      )
    ).toEqual([['site-caiu-9', 'site_caiu', [9]]]);
    expect(
      sitesQueCairamDeNovo([{ ...caida, status: 'processing' }], Date.now())
    ).toEqual([]);
  });

  it('knows which sites already have their continuation on the list', () => {
    const fontes = [
      site({ lidas: lidas(20) }),
      site({ continua_de: 9 }, { id: 10 }),
    ];
    expect([...continuadosNaLista(fontes)]).toEqual([9]);
  });

  it('names up to five pages left out and counts the rest', () => {
    const lido = siteLido(
      site({ lidas: lidas(20), de_fora: lidas(14), total: 34 })
    );
    expect(deForaNoCartao(lido)).toEqual({
      nomes: ['Página 0', 'Página 1', 'Página 2', 'Página 3', 'Página 4'],
      mais: 9,
    });
    expect(deForaNoCartao(siteLido(site({ de_fora: lidas(2) })))).toEqual({
      nomes: ['Página 0', 'Página 1'],
      mais: 0,
    });
  });

  it('offers "only the pasted page" when there are others, and "the whole site" to go back', () => {
    const todo = siteLido(site({ lidas: lidas(12) }));
    const soEla = siteLido(site({ lidas: lidas(1), so_a_colada: true }));
    const umaSo = siteLido(site({ lidas: lidas(1), so_achei_esta: true }));
    expect([podeUsarSoAColada(todo), podeLerOSiteTodo(todo)]).toEqual([
      true,
      false,
    ]);
    expect([podeUsarSoAColada(soEla), podeLerOSiteTodo(soEla)]).toEqual([
      false,
      true,
    ]);
    expect([podeUsarSoAColada(umaSo), podeLerOSiteTodo(umaSo)]).toEqual([
      false,
      false,
    ]);
    // A continuação ("Ler as que faltaram") não tem página colada.
    expect(
      podeUsarSoAColada(siteLido(site({ lidas: lidas(14), continua_de: 9 })))
    ).toBe(false);
  });
});
