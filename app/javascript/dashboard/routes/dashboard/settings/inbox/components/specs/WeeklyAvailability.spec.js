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

const montar = updateInbox =>
  shallowMount(WeeklyAvailability, {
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

// A pessoa mexe num dia, a caixa muda por fora, e ela salva: o que vai ao servidor.
const semanaSalva = async (numero, mudanca, novaCaixa) => {
  const updateInbox = vi.fn();
  const wrapper = montar(updateInbox);
  const slot = wrapper.vm.timeSlots.find(item => item.day === numero);
  wrapper.vm.onSlotUpdate(numero, { ...slot, ...mudanca });
  await wrapper.setProps({ inbox: novaCaixa });
  await wrapper.vm.updateInbox();
  const semana = updateInbox.mock.calls[0][1].working_hours;
  return n => semana.find(item => item.day_of_week === n);
};

describe('WeeklyAvailability', () => {
  it('a hora mexida fica, e o que mudou por fora entra em outro dia e no mesmo (#4084)', async () => {
    const outroDia = await semanaSalva(1, { from: '10:00 AM' }, caixa(16));
    expect(outroDia(1)).toMatchObject({ open_hour: 10, close_hour: 18 });
    expect(outroDia(5)).toMatchObject({ open_hour: 9, close_hour: 16 });

    const mesmoDia = await semanaSalva(5, { from: '10:00 AM' }, caixa(16));
    expect(mesmoDia(5)).toMatchObject({ open_hour: 10, close_hour: 16 });
  });

  it('o dia que a pessoa fechou continua fechado se por fora virou 24 h', async () => {
    const nova = caixa(18);
    Object.assign(nova.working_hours[5], {
      open_all_day: true,
      open_hour: 0,
      close_hour: 23,
      close_minutes: 59,
    });
    const doDia = await semanaSalva(
      5,
      { from: '', to: '', valid: false, openAllDay: false },
      nova
    );
    expect(doDia(5)).toMatchObject({
      closed_all_day: true,
      open_all_day: false,
    });
  });
});
