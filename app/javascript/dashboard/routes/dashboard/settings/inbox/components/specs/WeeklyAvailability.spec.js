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
  it('o dia que a pessoa mexeu fica, e o que mudou por fora entra nos outros (#4084)', async () => {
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
    const segunda = wrapper.vm.timeSlots.find(item => item.day === 1);
    wrapper.vm.onSlotUpdate(1, { ...segunda, from: '10:00 AM' });
    await wrapper.setProps({ inbox: caixa(16) });
    await wrapper.vm.updateInbox();

    const semana = updateInbox.mock.calls[0][1].working_hours;
    const doDia = numero => semana.find(item => item.day_of_week === numero);
    expect(doDia(1)).toMatchObject({ open_hour: 10, close_hour: 18 });
    expect(doDia(5)).toMatchObject({ open_hour: 9, close_hour: 16 });
  });
});
