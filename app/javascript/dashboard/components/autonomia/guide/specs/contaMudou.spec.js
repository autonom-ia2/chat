import { defineComponent, h, KeepAlive, nextTick, ref, shallowRef } from 'vue';
import { mount } from '@vue/test-utils';
import {
  acoesFeitas,
  aoMudarConta,
  avisarContaMudou,
  recursoDaAcao,
  relerNasTelas,
  useContaMudou,
} from '../contaMudou';

const telaQue = (familias, reler, ocupada) =>
  defineComponent({
    setup() {
      useContaMudou(familias, reler, ocupada);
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

  it('com a pessoa no meio de algo espera, e relê uma vez quando ela termina', async () => {
    const reler = vi.fn();
    const editando = ref(true);
    const wrapper = mount(telaQue(['contacts'], reler, () => editando.value));
    expect(relerNasTelas(['contacts/:id'])).toEqual([]);
    relerNasTelas(['contacts/:id']);
    expect(reler).not.toHaveBeenCalled();
    editando.value = false;
    await nextTick();
    expect(reler).toHaveBeenCalledTimes(1);
    editando.value = true;
    await nextTick();
    editando.value = false;
    await nextTick();
    expect(reler).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });

  it('a tela guardada também relê, mas não responde pela que está aberta', async () => {
    const reler = vi.fn();
    const guardada = telaQue(['labels'], reler);
    const outra = telaQue(['teams'], vi.fn());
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
