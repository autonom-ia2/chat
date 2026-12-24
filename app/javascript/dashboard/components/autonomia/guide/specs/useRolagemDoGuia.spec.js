import { ref } from 'vue';
import { useRolagemDoGuia } from '../useRolagemDoGuia';

// Uma conversa de 1000 px numa janela de 400; a resposta começa em 300.
const montar = ({ altura = 1000 } = {}) => {
  const el = {
    scrollTop: 0,
    scrollHeight: altura,
    clientHeight: 400,
    clientWidth: 300,
    getBoundingClientRect: () => ({ top: 0 }),
    querySelectorAll: () => [
      { getBoundingClientRect: () => ({ top: 300 - el.scrollTop }) },
    ],
  };
  return { el, rolagem: useRolagemDoGuia(ref(el)) };
};

describe('useRolagemDoGuia', () => {
  it('desce até o começo da resposta encostar no topo, e para', async () => {
    const { el, rolagem } = montar();
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(284);

    el.scrollHeight = 3000;
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(284);
  });

  it.each([
    ['roda', r => r.pessoaRolou()],
    ['barra', r => r.pegouABarra({ offsetX: 305 })],
    ['teclado', r => r.rolouPeloTeclado({ key: 'PageUp' })],
  ])('a pessoa rolou (%s): só volta na próxima pergunta', async (_, rolar) => {
    const { el, rolagem } = montar();
    rolar(rolagem);
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(0);

    await rolagem.aoFim();
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(284);
  });

  // A resposta estava em 860 e, pronta, ficou acima da pergunta nova, em 800.
  it.each([
    ['longa: a leitura fica onde está', 500, 1700, 440, 440],
    ['curta: a tela segue a próxima resposta', 500, 800, 440, 584],
    ['fora da vista: quem lê mais acima não sai de lá', 100, 1700, 100, 100],
  ])('a resposta que sobe (%s)', async (_, lendo, proxima, logo, fim) => {
    const { el, rolagem } = montar({ altura: 3000 });
    const em = topo => ({
      getBoundingClientRect: () => ({ top: topo - el.scrollTop }),
    });
    let aoVivo = 860;
    el.scrollTop = lendo;
    if (lendo === 100) rolagem.pessoaRolou();
    el.querySelectorAll = seletor =>
      seletor === '[data-fala-do-guia]' ? [em(800)] : [em(aoVivo)];

    const mantida = rolagem.manterResposta();
    aoVivo = proxima;
    await mantida;
    expect(el.scrollTop).toBe(logo);

    aoVivo = 600;
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(fim);
  });

  // Janela de 400 px, parada em 500 (à vista: de 500 a 900).
  it.each([
    ['abaixo: anda só até o fim dela', 850, 1100, 716],
    ['mais alta que a janela: mostra o fim, com os botões', 850, 1500, 1116],
    ['já inteira à vista: não anda', 550, 800, 500],
    ['acima: volta até o começo dela', 200, 450, 184],
  ])('a fala pedida (%s)', async (_, comeco, fim, esperado) => {
    const { el, rolagem } = montar({ altura: 3000 });
    el.scrollTop = 500;
    rolagem.pessoaRolou();
    const seletores = [];
    el.querySelectorAll = seletor => {
      seletores.push(seletor);
      const em = topo => topo - el.scrollTop;
      return [
        { getBoundingClientRect: () => ({ top: em(comeco), bottom: em(fim) }) },
      ];
    };

    await rolagem.mostrarFala(7);

    expect(seletores).toEqual(['[data-fala="7"]']);
    expect(el.scrollTop).toBe(esperado);
  });

  it('a resposta que pede uma decisão chega pelo fim, menos para quem rolou', async () => {
    const { el, rolagem } = montar({ altura: 3000 });
    await rolagem.mostrarDecisao();
    expect(el.scrollTop).toBe(3000);

    el.scrollTop = 500;
    rolagem.pessoaRolou();
    await rolagem.mostrarDecisao();
    expect(el.scrollTop).toBe(500);
  });

  it('tocar no vazio, ou rolar sem ter o que rolar, não solta a tela', async () => {
    const { el, rolagem } = montar({ altura: 400 });
    rolagem.pessoaRolou();
    el.scrollHeight = 1000;
    rolagem.pegouABarra({ offsetX: 150 });
    rolagem.rolouPeloTeclado({ key: 'a' });
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(284);
  });
});
