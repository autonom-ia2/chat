import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import WeeklyAvailability from '../WeeklyAvailability.vue';

const dia = (numero, fecha) => ({
  day_of_week: numero,
  closed_all_day: false,
  open_all_day: false,
  open_hour: 9,
  open_minutes: 0,
  close_hour: fecha,
  close_minutes: 0,
});
const caixa = fechaSexta => ({
  id: 5,
  working_hours_enabled: true,
  out_of_office_message: 'Voltamos às 9h.',
  timezone: 'America/Sao_Paulo',
  working_hours: [0, 1, 2, 3, 4, 5, 6].map(numero =>
    dia(numero, numero === 5 ? fechaSexta : 18)
  ),
});

describe('WeeklyAvailability', () => {
  it.each([
    [5, { from: '10:00 AM' }, { open_hour: 10, close_hour: 16 }],
    [1, { from: '10:00 AM' }, { open_hour: 9, close_hour: 16 }],
  ])(
    'a hora mexida no dia %i fica, e a sexta nova entra (#4084)',
    async (numero, mudanca, sexta) => {
      const updateInbox = vi.fn();
      const wrapper = shallowMount(WeeklyAvailability, {
        props: { inbox: caixa(18) },
        global: {
          plugins: [
            createStore({
              getters: {
                getCurrentRole: () => 'administrator',
                getCurrentUser: () => ({ id: 1, accounts: [] }),
                getCurrentAccountId: () => 1,
                'inboxes/getUIFlags': () => ({}),
              },
              actions: { 'inboxes/updateInbox': updateInbox },
            }),
          ],
          mocks: { $t: chave => chave },
        },
      });
      const slot = wrapper.vm.timeSlots.find(item => item.day === numero);
      wrapper.vm.onSlotUpdate(numero, { ...slot, ...mudanca });
      await wrapper.setProps({ inbox: caixa(16) });
      await wrapper.vm.updateInbox();

      const semana = updateInbox.mock.calls[0][1].working_hours;
      const doDia = n => semana.find(item => item.day_of_week === n);
      expect(doDia(numero).open_hour).toBe(10);
      expect(doDia(5)).toMatchObject(sexta);
    }
  );
});
