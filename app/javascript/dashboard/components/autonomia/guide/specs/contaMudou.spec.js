import { defineComponent, h, KeepAlive, nextTick, shallowRef } from 'vue';
import { mount } from '@vue/test-utils';
import {
  acoesFeitas,
  aoMudarConta,
  avisarContaMudou,
  recursoDaAcao,
  relerNasTelas,
  useContaMudou,
} from '../contaMudou';

const telaQue = (familias, reler) =>
  defineComponent({
    setup() {
      useContaMudou(familias, reler);
      return () => h('div');
    },
  });

describe('contaMudou', () => {
  it('entrega as ações a quem acompanha, até ele parar', () => {
    const ouvinte = vi.fn();
    const parar = aoMudarConta(ouvinte);
    avisarContaMudou(['POST labels']);
    avisarContaMudou();
    parar();
    avisarContaMudou(['POST teams']);
    expect(ouvinte.mock.calls).toEqual([[['POST labels']], [[]]]);
  });

  it('só conta o que deu certo no turno', () => {
    expect(
      acoesFeitas({
        passos: [
          { ok: true, acao: 'POST labels' },
          { ok: false, acao: 'POST teams' },
        ],
      })
    ).toEqual(['POST labels']);
    expect(acoesFeitas({ passos: [{ ok: false }] })).toEqual([]);
    expect(acoesFeitas({ passos: [] })).toEqual([]);
    expect(acoesFeitas(null)).toEqual([]);
  });

  it('tira o recurso da ação', () => {
    expect(recursoDaAcao('PATCH crm/pipelines/:id')).toBe('crm/pipelines/:id');
    expect(recursoDaAcao(undefined)).toBe('');
  });

  it('a tela aberta relê só o que é dela, uma vez por mudança', () => {
    const reler = vi.fn();
    const wrapper = mount(telaQue(['crm'], reler));
    expect(
      relerNasTelas(['crm/pipelines', 'crm/stages/:id', 'crmx', 'labels'])
    ).toEqual(['crmx', 'labels']);
    expect(reler).toHaveBeenCalledTimes(1);
    wrapper.unmount();
    expect(relerNasTelas(['crm/pipelines'])).toEqual(['crm/pipelines']);
  });

  it('a tela que não dá conta sozinha devolve o recurso', () => {
    const wrapper = mount(telaQue(['crm'], () => false));
    expect(relerNasTelas(['crm/pipelines'])).toEqual(['crm/pipelines']);
    wrapper.unmount();
  });

  it('a tela guardada também relê, mas não responde pela que está aberta', async () => {
    const reler = vi.fn();
    const guardada = telaQue(['labels'], reler);
    const outra = defineComponent({ render: () => h('p') });
    const atual = shallowRef(guardada);
    const wrapper = mount({
      setup: () => () => h(KeepAlive, null, [h(atual.value)]),
    });
    atual.value = outra;
    await nextTick();
    expect(relerNasTelas(['labels'])).toEqual(['labels']);
    expect(reler).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });
});
