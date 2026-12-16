import { pilulaDaCotacao } from '../fork/pilulaDaCotacao';
import {
  destaqueParaMostrar,
  diasDoDestaque,
  rotaDoDestaque,
  textoDoDestaque,
} from '../fork/destaqueNoMenu';

// #3719 PR 4 — o texto e o tom da pílula do item Cotação, e quem vê o cartão "Destaque no menu".
const t = (chave, valores) =>
  valores?.count !== undefined ? `${chave}:${valores.count}` : chave;

describe('pilulaDaCotacao', () => {
  it('dias grátis em verde, com o número que falta', () => {
    expect(pilulaDaCotacao({ pilula: 'gratis', dias: 4 }, t)).toEqual({
      texto: 'FORK_SIDEBAR.COTACAO.DIAS_GRATIS:4',
      tom: 'verde',
    });
    expect(pilulaDaCotacao({ pilula: 'oferta', dias: 7 }, t).texto).toBe(
      'FORK_SIDEBAR.COTACAO.DIAS_GRATIS:7'
    );
  });

  it('a oferta sem dias grátis vira "Novo"; os dias guardados zerados não têm pílula', () => {
    expect(pilulaDaCotacao({ pilula: 'oferta', dias: 0 }, t)).toEqual({
      texto: 'FORK_SIDEBAR.COTACAO.NOVO',
      tom: 'verde',
    });
    expect(pilulaDaCotacao({ pilula: 'gratis', dias: 0 }, t)).toBeNull();
  });

  it('último dia e pausa em âmbar; sem situação, sem pílula', () => {
    expect(pilulaDaCotacao({ pilula: 'ultimo_dia' }, t).tom).toBe('ambar');
    expect(pilulaDaCotacao({ pilula: 'pausa' }, t)).toEqual({
      texto: 'FORK_SIDEBAR.COTACAO.EM_PAUSA',
      tom: 'ambar',
    });
    expect(pilulaDaCotacao(null, t)).toBeNull();
    expect(pilulaDaCotacao({ pilula: 'outra' }, t)).toBeNull();
  });
});

describe('destaqueNoMenu', () => {
  const destaque = {
    id: 3,
    agente: 'agente_de_cotacao',
    banner_message: 'Cota no Aggilizador. {dias} dias grátis.',
    dias: 7,
  };
  const base = {
    destaques: [destaque],
    conta: { autonomia_insurance_oferta: true },
    administrador: true,
    cotacaoNoAr: true,
    fechados: [],
  };

  it('aparece só com a Cotação no ar, para quem administra a conta com a oferta', () => {
    expect(destaqueParaMostrar(base)).toBe(destaque);
    expect(destaqueParaMostrar({ ...base, cotacaoNoAr: false })).toBeNull();
    expect(destaqueParaMostrar({ ...base, administrador: false })).toBeNull();
    expect(destaqueParaMostrar({ ...base, conta: {} })).toBeNull();
    expect(destaqueParaMostrar({ ...base, fechados: [3] })).toBeNull();
    expect(
      destaqueParaMostrar({
        ...base,
        destaques: [{ ...destaque, agente: 'outro' }],
      })
    ).toBeNull();
  });

  // #3912 PR 4: o cartão da Prospecção, para quem administra a conta que vê a oferta dela; o botão abre a oferta.
  it('a Prospecção tem o cartão dela, com a oferta da Prospecção, mesmo sem a Cotação no ar', () => {
    const daProspeccao = { ...destaque, id: 4, agente: 'prospeccao' };
    const comAProspeccao = {
      ...base,
      destaques: [daProspeccao, destaque],
      conta: { autonomia_prospecting_oferta: true },
      cotacaoNoAr: false,
    };

    expect(destaqueParaMostrar(comAProspeccao)).toBe(daProspeccao);
    expect(destaqueParaMostrar({ ...comAProspeccao, conta: {} })).toBeNull();
    expect(
      destaqueParaMostrar({ ...comAProspeccao, administrador: false })
    ).toBeNull();
    // Fechado o da Prospecção, o da Cotação só aparece se a conta tiver a oferta dela.
    expect(
      destaqueParaMostrar({ ...comAProspeccao, fechados: [4] })
    ).toBeNull();
    expect(
      destaqueParaMostrar({
        ...comAProspeccao,
        fechados: [4],
        cotacaoNoAr: true,
        conta: {
          autonomia_prospecting_oferta: true,
          autonomia_insurance_oferta: true,
        },
      })
    ).toBe(destaque);
    expect(rotaDoDestaque(daProspeccao)).toBe('autonomia_prospecting_oferta');
    expect(rotaDoDestaque(destaque)).toBe('autonomia_insurance');
  });

  it('troca {dias} pelos dias grátis; com 0 dias, o texto sai', () => {
    expect(textoDoDestaque(destaque)).toBe(
      'Cota no Aggilizador. 7 dias grátis.'
    );
    expect(textoDoDestaque({ ...destaque, dias: 0 })).toBe('');
    // A linha curta do cartão compacto: só com dias.
    expect(diasDoDestaque(destaque)).toBe(7);
    expect(diasDoDestaque({ ...destaque, dias: null })).toBe(0);
    expect(textoDoDestaque({ banner_message: 'Sem número.' })).toBe(
      'Sem número.'
    );
  });
});
