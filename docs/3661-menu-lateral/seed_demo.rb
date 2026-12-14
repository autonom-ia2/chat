# Demo da #3661 (menu lateral): John com várias contas fictícias, flags iguais às da conta 1 da Hub2You
# (lidas pela Orquestração em 11/12/2026, só as colunas de flag) e a barra navy da produção.
FLAGS = {
  feature_flags: 9_094_241_222_486_130_663,
  feature_flags_ext_1: 9_223_372_036_854_742_007,
  feature_flags_ext_2: 1_153_765_928_194_801_663,
  feature_flags_ext_3: 44
}.freeze

config = InstallationConfig.find_or_initialize_by(name: 'SIDEBAR_BACKGROUND_COLOR')
config.value = '#0b1e3f'
config.locked = false
config.save!
GlobalConfig.clear_cache if GlobalConfig.respond_to?(:clear_cache)

john = User.find_by!(email: 'john@acme.inc')
['Corretora Alfa', 'Seguros Delta', 'Conta de teste'].each do |nome|
  conta = Account.find_or_create_by!(name: nome) { |a| a.locale = 'pt_BR' }
  AccountUser.find_or_create_by!(account: conta, user: john) { |au| au.role = :administrator }
end

Account.find_each do |conta|
  conta.update_columns(FLAGS)
  conta.reload.enable_features!('menu_lateral_novo')
  puts "conta #{conta.id} #{conta.name}: menu_lateral_novo=#{conta.reload.feature_enabled?('menu_lateral_novo')}"
end
puts "John em #{john.reload.accounts.count} contas"
