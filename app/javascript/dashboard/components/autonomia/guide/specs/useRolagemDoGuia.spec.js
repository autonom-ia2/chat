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

  // A resposta estava em 900 e, pronta, ficou acima da pergunta nova, em 840.
  it.each([
    ['longa: a leitura fica onde está', 1700, 440],
    ['curta: a tela segue a próxima resposta', 800, 584],
  ])('a resposta que sobe leva a tela junto (%s)', async (_, proxima, fim) => {
    const { el, rolagem } = montar({ altura: 3000 });
    const em = topo => ({
      getBoundingClientRect: () => ({ top: topo - el.scrollTop }),
    });
    let aoVivo = 900;
    el.scrollTop = 500;
    el.querySelectorAll = seletor =>
      seletor === '[data-fala-do-guia]' ? [em(840)] : [em(aoVivo)];

    const mantida = rolagem.manterResposta();
    aoVivo = proxima;
    await mantida;
    expect(el.scrollTop).toBe(440);

    aoVivo = 600;
    await rolagem.acompanharResposta();
    expect(el.scrollTop).toBe(fim);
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
