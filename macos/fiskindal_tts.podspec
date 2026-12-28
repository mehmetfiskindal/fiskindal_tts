#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html
#
Pod::Spec.new do |s|
    s.name             = 'fiskindal_tts'
    s.version          = '4.2.5'
    s.summary          = 'macOS implementation of the fiskindal_tts plugin.'
    s.description      = <<-DESC
  A flutter text to speech plugin
                         DESC
    s.homepage         = 'https://fiskindal.com'
    s.license          = { :file => '../LICENSE' }
    s.author           = { 'Mehmet Fiskindal' => 'https://fiskindal.com' }
    s.source           = { :path => '.' }
    s.source_files = 'Classes/**/*'
    s.resource_bundles = { 'fiskindal_tts_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
    s.dependency 'FlutterMacOS'
  
    s.platform = :osx, '10.15'
    s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
    s.swift_version = '5.0'

    s.test_spec 'Tests' do |test_spec|
      test_spec.source_files = 'Tests/**/*'
    end
  
  end