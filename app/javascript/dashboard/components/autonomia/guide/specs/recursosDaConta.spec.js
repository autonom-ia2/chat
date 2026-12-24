// #4084 — toda ação de escrita do Guia tem dono: a tela que mostra o que ela muda.
// Recurso novo sem cadastro faria qualquer tela aberta ser refeita.
import formatos from '../../../../../../../lib/operator_guide/formatos-das-acoes.json';
import { recursoDaAcao } from '../contaMudou';
import { cadastroDe, telaMostra } from '../recursosDaConta';

const rota = path => ({ path: `/app/accounts/1/${path}`, name: 'tela' });

describe('recursosDaConta', () => {
  it('todo recurso que o Guia muda está em RECURSOS', () => {
    const recursos = Object.keys(formatos).map(recursoDaAcao);
    expect(recursos.length).toBeGreaterThan(500);
    expect(recursos.filter(recurso => !cadastroDe(recurso))).toEqual([]);
  });

  it('o que o Guia fez só chega à tela que o mostra', () => {
    const importacao = 'contact_imports/:id/confirm';
    expect(telaMostra(rota('contacts'), importacao)).toBe(true);
    expect(telaMostra(rota('reports/overview'), importacao)).toBe(false);
    expect(telaMostra(rota('captain/2/documents'), 'captain/documents')).toBe(
      true
    );
    expect(telaMostra(rota('inbox-view'), 'notifications/read_all')).toBe(true);
    expect(
      telaMostra(rota('crm/caixas'), 'autonomia/inboxes/:inbox_id/quem_atende')
    ).toBe(true);
    expect(telaMostra(rota('calls'), 'whatsapp_calls/initiate')).toBe(true);
    expect(telaMostra(rota('settings/inboxes/list'), 'waha_inboxes')).toBe(
      true
    );
    expect(telaMostra(rota('settings/labels/list'), 'waha_inboxes')).toBe(
      false
    );
  });

  it('a montagem dos Primeiros passos chega ao funil, às etiquetas e ao agente, sem refazer a própria tela', () => {
    expect(cadastroDe('primeiros_passos')).toBeDefined();
    ['crm/kanban', 'settings/labels/list', 'agents', 'settings/inicio'].forEach(
      tela => expect(telaMostra(rota(tela), 'primeiros_passos')).toBe(true)
    );
    expect(telaMostra(rota('primeiros-passos'), 'primeiros_passos')).toBe(
      false
    );
    expect(telaMostra(rota('primeiros-passos'), 'labels')).toBe(true);
  });
});
