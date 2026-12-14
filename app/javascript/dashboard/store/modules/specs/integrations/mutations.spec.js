import types from '../../../mutation-types';
import { mutations } from '../../integrations';

describe('#mutations', () => {
  describe('#GET_INTEGRATIONS', () => {
    it('set integrations records', () => {
      const state = { records: [] };
      mutations[types.SET_INTEGRATIONS](state, [
        {
          id: 1,
          name: 'test1',
          logo: 'test',
          enabled: true,
        },
      ]);
      expect(state.records).toEqual([
        {
          id: 1,
          name: 'test1',
          logo: 'test',
          enabled: true,
        },
      ]);
    });
  });

  describe('#ADD_INTEGRATION_HOOKS', () => {
    it('set integrations hook records', () => {
      const state = { records: [{ id: 'dialogflow', hooks: [] }] };
      const hookRecord = {
        id: 1,
        app_id: 'dialogflow',
        status: false,
        inbox: { id: 1, name: 'Chatwoot' },
        account_id: 1,
        hook_type: 'inbox',
        settings: { project_id: 'test', credentials: {} },
      };
      mutations[types.ADD_INTEGRATION_HOOKS](state, hookRecord);
      expect(state.records).toEqual([
        {
          id: 'dialogflow',
          enabled: true,
          hooks: [hookRecord],
        },
      ]);
    });
  });

  describe('#DELETE_INTEGRATION_HOOKS', () => {
    it('delete integrations hook record', () => {
      const state = {
        records: [
          {
            id: 'dialogflow',
            hooks: [
              {
                id: 1,
                app_id: 'dialogflow',
                status: false,
                inbox: { id: 1, name: 'Chatwoot' },
                account_id: 1,
                hook_type: 'inbox',
                settings: { project_id: 'test', credentials: {} },
              },
            ],
          },
        ],
      };
      mutations[types.DELETE_INTEGRATION_HOOKS](state, {
        appId: 'dialogflow',
        hookId: 1,
      });
      expect(state.records).toEqual([
        {
          id: 'dialogflow',
          enabled: false,
          hooks: [],
        },
      ]);
    });
  });

  describe('#UPDATE_INTEGRATION_HOOK (#3508)', () => {
    it('troca só o hook salvo, e a integração fica ligada', () => {
      const state = {
        records: [
          {
            id: 'crm_kanban_ai',
            enabled: false,
            hooks: [{ id: 3, app_id: 'crm_kanban_ai', settings: {} }],
          },
          { id: 'slack', enabled: false, hooks: [] },
        ],
      };
      const novo = {
        id: 3,
        app_id: 'crm_kanban_ai',
        settings: { enabled: true },
      };
      mutations[types.UPDATE_INTEGRATION_HOOK](state, novo);
      expect(state.records).toEqual([
        { id: 'crm_kanban_ai', enabled: true, hooks: [novo] },
        { id: 'slack', enabled: false, hooks: [] },
      ]);
    });
  });
});
